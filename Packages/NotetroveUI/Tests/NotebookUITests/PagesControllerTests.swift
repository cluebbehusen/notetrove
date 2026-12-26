import NotebookEditing
import NotebookFormat
import NotebookStore
import Testing
import UIKit

@testable import NotebookUI

/// What tools find and change on pages that are laid out as on the screen.
@MainActor
@Suite final class PagesControllerTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "PagesTests-\(UUID().uuidString)")
    private let store: UserDefaults
    private let storeName = "PagesTests-\(UUID().uuidString)"

    init() throws {
        store = try #require(UserDefaults(suiteName: storeName))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: storeName)
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            print("could not remove \(folder.path): \(error)")
        }
    }

    /// A page of paper, and one in landscape below it, which is shown smaller.
    private func pages() async throws -> PagesController {
        let root = folder.appending(path: "Library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let library = Library(FolderLocation(root), privateCopies: folder.appending(path: "Private"))
        let new = Notebook.new(size: .letter, pattern: .blank, by: DeviceID(value: 1))
        let session = await NotebookSession(
            try await library.create(new, as: NotebookReference(title: "Notes")),
            in: library
        )
        let first = try #require(session.pageList.pages.first)
        await session.load(first)
        // The most common width decides about the size of the others.
        session.addPage(after: first)
        session.addPage(after: first, size: PaperSize.letter.turned, pattern: .blank)
        let pages = PagesController(
            session: session,
            tools: ToolModel(store),
            settings: AppSettings(store),
            editor: EditorState()
        )
        pages.view.frame = CGRect(x: 0, y: 0, width: 800, height: 2400)
        pages.view.layoutIfNeeded()
        pages.updateProperties()
        return pages
    }

    @discardableResult
    private func write(_ number: UInt32, x: Double = 100, y: Double, in pages: PagesController) throws -> Stroke {
        let id = pages.session.pageList.pages[0]
        let points = [StrokePoint(x: x, y: y, width: 4), StrokePoint(x: x + 200, y: y, width: 4)]
        let stroke = try #require(Stroke(id: StrokeID(value: number), ink: .pen, color: .black, points: points))
        let layer = try #require(pages.session.pages[id]?.loaded?.layer(forHighlights: false))
        #expect(pages.session.perform(.ink(id, [.adding(stroke, to: layer)])))
        return stroke
    }

    private func strokes(on page: Int, in pages: PagesController) throws -> [Stroke] {
        let loaded = try #require(pages.session.pages[pages.session.pageList.pages[page]]?.loaded)
        return loaded.layers.flatMap(\.strokes)
    }

    /// A point of a page among all pages.
    private func place(_ x: Double, _ y: Double, on page: Int = 0, in pages: PagesController) throws -> CGPoint {
        try #require(pages.place(of: pages.session.pageList.pages[page])).contentPoint(CGPoint(x: x, y: y))
    }

    // MARK: Hovering

    @Test func theLassoMarksWhatATapWouldSelect() async throws {
        let pages = try await pages()
        let line = try write(1, y: 200, in: pages)
        try write(2, y: 400, in: pages)
        pages.tools.tool = .lasso
        pages.hover.show(at: try place(200, 203, in: pages))
        #expect(pages.hover.strokes == [line])
        pages.hover.show(at: try place(200, 300, in: pages))
        #expect(pages.hover.strokes.isEmpty)

        // Over a selection, a touch moves it and selects nothing.
        let point = try place(200, 200, in: pages)
        pages.lasso.pen(.began, [point])
        pages.lasso.pen(.ended, [point])
        pages.hover.show(at: point)
        #expect(pages.hover.strokes.isEmpty)
    }

    @Test func theEraserMarksWhatItWouldRemove() async throws {
        let pages = try await pages()
        let lines = [try write(1, y: 200, in: pages), try write(2, y: 206, in: pages)]
        pages.tools.tool = .eraser
        pages.hover.show(at: try place(200, 203, in: pages))
        #expect(pages.hover.strokes == lines)
        // It takes only a part of them.
        pages.tools.eraser = .partial
        pages.hover.refresh()
        #expect(pages.hover.strokes.isEmpty)
        #expect(try strokes(on: 0, in: pages) == lines)
    }

    @Test func nothingIsMarkedForAPenOrWhileWriting() async throws {
        let pages = try await pages()
        try write(1, y: 200, in: pages)
        let point = try place(200, 200, in: pages)
        pages.hover.show(at: point)
        #expect(pages.hover.strokes.isEmpty)
        pages.tools.tool = .lasso
        pages.hover.refresh()
        #expect(pages.hover.strokes.count == 1)
        pages.session.isPenDown = true
        pages.hover.show(at: point)
        #expect(pages.hover.strokes.isEmpty)
    }

    // MARK: Moving to another page

    private func drag(from start: CGPoint, to end: CGPoint, in pages: PagesController) {
        for (phase, point) in [(PenGesture.Phase.began, start), (.ended, start), (.began, start)] {
            pages.lasso.pen(phase, [point])
        }
        pages.lasso.pen(.moved, [end])
        pages.lasso.pen(.ended, [end])
    }

    /// The second page is shown smaller, so the strokes have to get larger to look the same.
    @Test func aSelectionLooksTheSameOnASmallerPage() async throws {
        let pages = try await pages()
        try write(1, y: 200, in: pages)
        let start = try place(200, 200, in: pages)
        let end = try place(396, 300, on: 1, in: pages)
        drag(from: start, to: end, in: pages)
        #expect(try strokes(on: 0, in: pages).isEmpty)
        let moved = try #require(try strokes(on: 1, in: pages).first)
        let scale = 792.0 / 612
        #expect(abs(moved.transform.a - scale) < 0.001)
        let middle = moved.transform.applied(to: PagePoint(x: 200, y: 200))
        #expect(abs(middle.x - 396) < 0.01)
        #expect(abs(middle.y - 300) < 0.01)

        await pages.session.undo()
        #expect(try strokes(on: 0, in: pages).count == 1)
        #expect(try strokes(on: 1, in: pages).isEmpty)
    }

    /// Between two pages, the middle goes to the nearer one. Beside a page, it stays at its edge.
    @Test func theMiddleOfASelectionStaysOnAPage() async throws {
        let pages = try await pages()
        try write(1, y: 200, in: pages)
        drag(from: try place(200, 200, in: pages), to: CGPoint(x: -500, y: try place(0, 100, in: pages).y), in: pages)
        let stroke = try #require(try strokes(on: 0, in: pages).first)
        let middle = stroke.transform.applied(to: PagePoint(x: 200, y: 200))
        #expect(abs(middle.x) < 0.01)
        #expect(abs(middle.y - 100) < 0.01)
    }

    /// Two strokes far apart, and the middle between them in the opposite corner.
    @Test func aMoveNeverTakesEverythingOutOfSight() async throws {
        let pages = try await pages()
        let lines = [try write(1, y: 100, in: pages), try write(2, x: 350, y: 700, in: pages)]
        pages.lasso.pen(.began, [try place(5, 5, in: pages)])
        pages.lasso.pen(
            .moved,
            [try place(600, 5, in: pages), try place(600, 780, in: pages), try place(5, 780, in: pages)]
        )
        pages.lasso.pen(.ended, [])
        pages.lasso.pen(.began, [try place(325, 400, in: pages)])
        pages.lasso.pen(.moved, [try place(620, 0, in: pages)])
        pages.lasso.pen(.ended, [])
        #expect(try strokes(on: 0, in: pages) == lines)
    }

    /// Someone undoes with the keyboard while the pen still holds the stroke.
    @Test func anUndoEndsTheMove() async throws {
        let pages = try await pages()
        try write(1, y: 200, in: pages)
        let start = try place(200, 200, in: pages)
        for phase in [PenGesture.Phase.began, .ended, .began] {
            pages.lasso.pen(phase, [start])
        }
        pages.lasso.pen(.moved, [try place(300, 300, in: pages)])
        await pages.session.undo()
        pages.lasso.refresh()
        #expect(pages.heldPage == nil)
        #expect(pages.editor.selection == nil)
        // What the pen still does has no effect.
        pages.lasso.pen(.moved, [try place(100, 100, in: pages)])
        pages.lasso.pen(.ended, [try place(100, 100, in: pages)])
        #expect(try strokes(on: 0, in: pages).isEmpty)
    }

    @Test func aCancelledMoveChangesNothing() async throws {
        let pages = try await pages()
        let line = try write(1, y: 200, in: pages)
        let start = try place(200, 200, in: pages)
        for phase in [PenGesture.Phase.began, .ended, .began] {
            pages.lasso.pen(phase, [start])
        }
        pages.lasso.pen(.moved, [try place(300, 300, on: 1, in: pages)])
        pages.lasso.pen(.cancelled, [])
        #expect(try strokes(on: 0, in: pages) == [line])
        #expect(try strokes(on: 1, in: pages).isEmpty)
        #expect(pages.heldPage == nil)
    }
}
