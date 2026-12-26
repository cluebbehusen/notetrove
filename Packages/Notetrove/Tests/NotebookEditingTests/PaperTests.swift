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

    @Test(arguments: [
        PaperSize.letter, .legal, .tabloid, .a3, .a4, .a5, PaperSize(width: 142, height: 142),
        PaperSize(width: 720, height: 2880),
    ])
    func canBeChosenInBothDirections(_ size: PaperSize) {
        #expect(size.isAllowed)
        #expect(size.turned.isAllowed)
        #expect(size.turned == PaperSize(width: size.height, height: size.width))
    }

    @Test(arguments: [
        PaperSize(width: 100, height: 300), PaperSize(width: 3000, height: 2000), PaperSize(width: 200, height: 801),
        PaperSize(width: 0, height: 0), PaperSize(width: -200, height: -200), PaperSize(width: .nan, height: 200),
    ])
    func cannotBeChosen(_ size: PaperSize) {
        #expect(!size.isAllowed)
        #expect(!size.turned.isAllowed)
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
}
