import NotebookEditing
import NotebookFormat
import NotebookStore
import Testing
import UIKit

@testable import NotebookUI

/// What tools find and change on pages that are laid out as on the screen.
@MainActor
@Suite struct PagesControllerTests {
    private let setting: PagesSetting

    init() throws {
        setting = try PagesSetting()
    }

    // MARK: Hovering

    @Test func theLassoMarksWhatATapWouldSelect() async throws {
        let pages = try await setting.pages()
        let line = try setting.write(1, y: 200, in: pages)
        try setting.write(2, y: 400, in: pages)
        pages.tools.tool = .lasso
        pages.hover.show(at: try setting.place(200, 203, in: pages))
        #expect(pages.hover.strokes == [line])
        pages.hover.show(at: try setting.place(200, 300, in: pages))
        #expect(pages.hover.strokes.isEmpty)

        // Over a selection, a touch moves it and selects nothing.
        let point = try setting.place(200, 200, in: pages)
        pages.lasso.pen(.began, [point])
        pages.lasso.pen(.ended, [point])
        pages.hover.show(at: point)
        #expect(pages.hover.strokes.isEmpty)
    }

    @Test func theEraserMarksWhatItWouldRemove() async throws {
        let pages = try await setting.pages()
        let lines = [try setting.write(1, y: 200, in: pages), try setting.write(2, y: 206, in: pages)]
        pages.tools.tool = .eraser
        pages.hover.show(at: try setting.place(200, 203, in: pages))
        #expect(pages.hover.strokes == lines)
        // It takes only a part of them.
        pages.tools.eraser = .partial
        pages.hover.refresh()
        #expect(pages.hover.strokes.isEmpty)
        #expect(try setting.strokes(on: 0, in: pages) == lines)
    }

    @Test func nothingIsMarkedForAPenOrWhileWriting() async throws {
        let pages = try await setting.pages()
        try setting.write(1, y: 200, in: pages)
        let point = try setting.place(200, 200, in: pages)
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
        let pages = try await setting.pages()
        try setting.write(1, y: 200, in: pages)
        let start = try setting.place(200, 200, in: pages)
        let end = try setting.place(396, 300, on: 1, in: pages)
        drag(from: start, to: end, in: pages)
        #expect(try setting.strokes(on: 0, in: pages).isEmpty)
        let moved = try #require(try setting.strokes(on: 1, in: pages).first)
        let scale = 792.0 / 612
        #expect(abs(moved.transform.a - scale) < 0.001)
        let middle = moved.transform.applied(to: PagePoint(x: 200, y: 200))
        #expect(abs(middle.x - 396) < 0.01)
        #expect(abs(middle.y - 300) < 0.01)

        await pages.session.undo()
        #expect(try setting.strokes(on: 0, in: pages).count == 1)
        #expect(try setting.strokes(on: 1, in: pages).isEmpty)
    }

    /// Between two pages, the middle goes to the nearer one. Beside a page, it stays at its edge.
    @Test func theMiddleOfASelectionStaysOnAPage() async throws {
        let pages = try await setting.pages()
        try setting.write(1, y: 200, in: pages)
        drag(
            from: try setting.place(200, 200, in: pages),
            to: CGPoint(x: -500, y: try setting.place(0, 100, in: pages).y),
            in: pages
        )
        let stroke = try #require(try setting.strokes(on: 0, in: pages).first)
        let middle = stroke.transform.applied(to: PagePoint(x: 200, y: 200))
        #expect(abs(middle.x) < 0.01)
        #expect(abs(middle.y - 100) < 0.01)
    }

    /// Two strokes far apart, and the middle between them in the opposite corner.
    @Test func aMoveNeverTakesEverythingOutOfSight() async throws {
        let pages = try await setting.pages()
        let lines = [try setting.write(1, y: 100, in: pages), try setting.write(2, x: 350, y: 700, in: pages)]
        pages.lasso.pen(.began, [try setting.place(5, 5, in: pages)])
        pages.lasso.pen(
            .moved,
            [
                try setting.place(600, 5, in: pages), try setting.place(600, 780, in: pages),
                try setting.place(5, 780, in: pages),
            ]
        )
        pages.lasso.pen(.ended, [])
        pages.lasso.pen(.began, [try setting.place(325, 400, in: pages)])
        pages.lasso.pen(.moved, [try setting.place(620, 0, in: pages)])
        pages.lasso.pen(.ended, [])
        #expect(try setting.strokes(on: 0, in: pages) == lines)
    }

    /// Someone undoes with the keyboard while the pen still holds the stroke.
    @Test func anUndoEndsTheMove() async throws {
        let pages = try await setting.pages()
        try setting.write(1, y: 200, in: pages)
        let start = try setting.place(200, 200, in: pages)
        for phase in [PenGesture.Phase.began, .ended, .began] {
            pages.lasso.pen(phase, [start])
        }
        pages.lasso.pen(.moved, [try setting.place(300, 300, in: pages)])
        await pages.session.undo()
        pages.selection.refresh()
        #expect(pages.heldPage == nil)
        #expect(pages.editor.selection == nil)
        // What the pen still does has no effect.
        pages.lasso.pen(.moved, [try setting.place(100, 100, in: pages)])
        pages.lasso.pen(.ended, [try setting.place(100, 100, in: pages)])
        #expect(try setting.strokes(on: 0, in: pages).isEmpty)
    }

    @Test func aCancelledMoveChangesNothing() async throws {
        let pages = try await setting.pages()
        let line = try setting.write(1, y: 200, in: pages)
        let start = try setting.place(200, 200, in: pages)
        for phase in [PenGesture.Phase.began, .ended, .began] {
            pages.lasso.pen(phase, [start])
        }
        pages.lasso.pen(.moved, [try setting.place(300, 300, on: 1, in: pages)])
        pages.lasso.pen(.cancelled, [])
        #expect(try setting.strokes(on: 0, in: pages) == [line])
        #expect(try setting.strokes(on: 1, in: pages).isEmpty)
        #expect(pages.heldPage == nil)
    }
}
