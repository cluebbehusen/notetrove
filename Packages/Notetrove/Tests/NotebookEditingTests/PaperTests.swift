import Foundation
import NotebookFormat
import Testing

@testable import NotebookEditing

@MainActor
@Suite struct PaperTests {
    private let setting: Setting

    init() throws {
        setting = try Setting()
    }

    @Test func theUsualPaperDependsOnTheRegion() {
        #expect(PaperSize.usual(in: Locale(identifier: "en_US")) == .letter)
        #expect(PaperSize.usual(in: Locale(identifier: "de_DE")) == .a4)
    }

    @Test func canBeTurned() {
        #expect(PaperSize.a5.turned == PaperSize(width: 595, height: 420))
    }

    /// Pages that people have already must keep fitting to new ones.
    @Test(arguments: [PaperSize.letter, .a4]) func linesOnUsualPaperStayWhereTheyAre(_ size: PaperSize) {
        let pattern = Background.new(.ruled, on: size).pattern
        #expect(pattern.origin.y == 96)
        #expect(pattern.margin == 72)
    }

    @Test func smallPaperHasASmallerMargin() {
        let card = Background.new(.ruled, on: PaperSize(width: 200, height: 150)).pattern
        #expect(card.origin.y == 24)
        #expect(card.margin == 25)
        #expect(Background.new(.ruled, on: .a5).pattern.origin.y == 72)
        #expect(Background.new(.grid, on: .a5).pattern.margin == nil)
    }

    @Test func aNotebookCanHaveDifferentPaper() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        session.addPage(after: first, size: PaperSize.a5.turned, pattern: .dots)
        let second = try #require(session.pages[session.pageList.pages[1]]?.loaded)
        #expect(second.page.width == 595)
        #expect(second.page.height == 420)
        #expect(second.contents.background.pattern.kind == .dots)
        // The next one is like the one before it.
        session.addPage(after: second.page.id)
        #expect(session.pages[session.pageList.pages[2]]?.loaded?.page.width == 595)
        await session.undo()
        await session.undo()
        #expect(session.pageList.pages == [first])
    }

    @Test func aNotebookCanHaveACanvas() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        let canvas = try #require(session.addCanvas(after: first))
        #expect(session.addCanvas(after: PageID()) == nil)
        let page = try #require(session.pages[canvas]?.loaded)
        #expect(page.page.isCanvas && page.isEditable && page.layers.map(\.isForHighlights) == [true, false])
        let far = try stroke(1, x: -4000, y: 9000)
        #expect(session.perform(.contents([canvas: [try #require(page.adding([far], forHighlights: false))]])))
        // A page after a canvas is like the other pages.
        session.addPage(after: canvas)
        #expect(session.pages[session.pageList.pages[2]]?.loaded?.page.width == 612)
        #expect(await session.close())
        let again = try await setting.session()
        #expect(again.pages[canvas]?.loaded?.layers.last?.strokes == [far])
        #expect(again.pages[canvas]?.loaded?.page.isCanvas == true)
    }
}
