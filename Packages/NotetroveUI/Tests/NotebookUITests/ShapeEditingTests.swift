import NotebookEditing
import NotebookFormat
import NotebookGeometry
import Testing
import UIKit

@testable import NotebookUI

/// Making shapes, and changing them with a pen or a finger.
@MainActor
@Suite struct ShapeEditingTests {
    private let setting: PagesSetting
    private let frame = PageRect(x: 100, y: 100, width: 200, height: 120)

    init() throws {
        setting = try PagesSetting()
    }

    private func tap(_ x: Double, _ y: Double, in pages: PagesController) throws {
        let point = try setting.place(x, y, in: pages)
        pages.lasso.pen(.began, [point])
        pages.lasso.pen(.ended, [point])
    }

    private func drag(from start: (Double, Double), to end: (Double, Double), in pages: PagesController) throws {
        pages.lasso.pen(.began, [try setting.place(start.0, start.1, in: pages)])
        pages.lasso.pen(.moved, [try setting.place(end.0, end.1, in: pages)])
        pages.lasso.pen(.ended, [try setting.place(end.0, end.1, in: pages)])
    }

    // MARK: Selecting

    @Test func aTapSelectsWhatIsNearest() async throws {
        let pages = try await setting.pages()
        let box = try setting.addBox(frame, in: pages)
        let line = try setting.write(1, x: 120, y: 160, in: pages)
        try tap(100, 140, in: pages)
        #expect(pages.selection.selection?.chosen == PageSelection(items: [box.id]))
        #expect(pages.selection.selection?.shape == box)
        // Also inside of it, and a stroke there comes first.
        pages.selection.deselect()
        try tap(290, 210, in: pages)
        #expect(pages.selection.selection?.shape == box)
        try tap(200, 160, in: pages)
        #expect(pages.selection.selection?.chosen == PageSelection(strokes: [line.id]))
        try tap(500, 500, in: pages)
        #expect(pages.selection.selection == nil)
        #expect(pages.editor.selection == nil)
    }

    @Test func aFingerSelectsShapesOnly() async throws {
        let pages = try await setting.pages()
        let box = try setting.addBox(frame, in: pages)
        try setting.write(1, x: 120, y: 160, in: pages)
        try setting.write(2, x: 120, y: 400, in: pages)
        pages.selection.tap(at: try setting.place(200, 160, in: pages), includingStrokes: false)
        #expect(pages.selection.selection?.shape == box)
        pages.selection.tap(at: try setting.place(200, 400, in: pages), includingStrokes: false)
        #expect(pages.selection.selection == nil)
    }

    @Test func aLassoSelectsShapesAndStrokes() async throws {
        let pages = try await setting.pages()
        let box = try setting.addBox(frame, in: pages)
        let line = try setting.write(1, x: 120, y: 300, in: pages)
        pages.lasso.pen(.began, [try setting.place(50, 50, in: pages)])
        let corners = [(400.0, 50.0), (400, 350), (50, 350)]
        pages.lasso.pen(.moved, try corners.map { try setting.place($0.0, $0.1, in: pages) })
        pages.lasso.pen(.ended, [])
        #expect(pages.selection.selection?.chosen == PageSelection(strokes: [line.id], items: [box.id]))
        #expect(pages.selection.selection?.shape == nil)
    }

    @Test func theToolDecidesWhatAHoverMarks() async throws {
        let pages = try await setting.pages()
        let box = try setting.addBox(frame, in: pages)
        let point = try setting.place(100, 140, in: pages)
        for tool in [Tool.lasso, .eraser] {
            pages.tools.tool = tool
            pages.hover.show(at: point)
            #expect(pages.hover.shapes == [box])
        }
        pages.tools.eraser = .partial
        pages.hover.show(at: point)
        #expect(pages.hover.shapes.isEmpty)
    }

    // MARK: Changing

    @Test func writingMovesWithItsBox() async throws {
        let pages = try await setting.pages()
        let box = try setting.addBox(frame, in: pages)
        let lines = [try setting.write(1, x: 80, y: 160, in: pages), try setting.write(2, x: 95, y: 170, in: pages)]
        // Both begin left of the box, so they aren't part of it.
        try tap(100, 110, in: pages)
        #expect(pages.selection.selection?.all == PageSelection(items: [box.id]))
        pages.selection.deselect()
        try setting.addBox(PageRect(x: 60, y: 60, width: 400, height: 300), in: pages)
        try tap(60, 100, in: pages)
        try drag(from: (62, 300), to: (112, 340), in: pages)
        let shapes = try setting.shapes(in: pages)
        #expect(shapes.map(\.frame.x) == [150, 110] && shapes.map(\.frame.y) == [140, 100])
        let moved = try setting.strokes(on: 0, in: pages)
        #expect(moved.map(\.transform.e) == [50, 50] && moved.map(\.transform.f) == [40, 40])
        // It is still selected, and everything comes back in one step.
        #expect(pages.selection.selection?.chosen.items.count == 1)
        await pages.session.undo()
        #expect(try setting.strokes(on: 0, in: pages) == lines)
        #expect(try setting.shapes(in: pages).map(\.frame.x) == [100, 60])
    }

    @Test func aHandleChangesTheSize() async throws {
        let pages = try await setting.pages()
        try setting.addBox(frame, in: pages)
        let line = try setting.write(1, x: 95, y: 160, in: pages)
        try tap(100, 110, in: pages)
        try drag(from: (303, 222), to: (353, 262), in: pages)
        #expect(try setting.shapes(in: pages).map(\.frame) == [PageRect(x: 100, y: 100, width: 250, height: 160)])
        #expect(pages.selection.selection?.shape?.frame.width == 250)
        #expect(try setting.strokes(on: 0, in: pages) == [line])
        // The side moves in one direction only.
        try drag(from: (100, 180), to: (140, 300), in: pages)
        #expect(try setting.shapes(in: pages).map(\.frame) == [PageRect(x: 140, y: 100, width: 210, height: 160)])
        await pages.session.undo()
        await pages.session.undo()
        #expect(try setting.shapes(in: pages).map(\.frame) == [frame])
    }

    /// A touch without movement must not add a step that undoes nothing.
    @Test func touchingAHandleChangesNothing() async throws {
        let pages = try await setting.pages()
        try setting.addBox(frame, in: pages)
        try tap(100, 110, in: pages)
        try tap(300, 220, in: pages)
        await pages.session.undo()
        #expect(try setting.shapes(in: pages).isEmpty)
    }

    @Test func aCancelledSizeChangesNothing() async throws {
        let pages = try await setting.pages()
        try setting.addBox(frame, in: pages)
        try tap(100, 110, in: pages)
        pages.lasso.pen(.began, [try setting.place(300, 220, in: pages)])
        pages.lasso.pen(.moved, [try setting.place(400, 400, in: pages)])
        #expect(pages.editor.selection == nil && pages.heldPage != nil)
        pages.lasso.pen(.cancelled, [])
        #expect(try setting.shapes(in: pages).map(\.frame) == [frame])
        #expect(pages.heldPage == nil && !pages.selection.isHeld)
    }

    @Test func theSelectionBarChangesShapes() async throws {
        let pages = try await setting.pages()
        let box = try setting.addBox(PageRect(x: 60, y: 60, width: 400, height: 300), in: pages)
        let line = try setting.write(1, x: 120, y: 160, in: pages)
        try tap(60, 110, in: pages)
        pages.selection.perform(.recolor(0xC23B_2CFF))
        // The writing keeps its color. It wasn't selected.
        #expect(try setting.shapes(in: pages).first?.stroke?.color == PageColor(rgba: 0xC23B_2CFF))
        #expect(try setting.strokes(on: 0, in: pages) == [line])
        pages.selection.perform(.duplicate)
        #expect(try setting.shapes(in: pages).map(\.frame.x) == [60, 74])
        #expect(try setting.strokes(on: 0, in: pages).count == 2)
        #expect(pages.selection.selection?.shape?.frame.x == 74)
        // The writing of the original is inside of the copy too.
        #expect(pages.selection.selection?.all.strokes.contains(line.id) == false)
        pages.selection.perform(.delete)
        #expect(try setting.shapes(in: pages).map(\.id) == [box.id])
        #expect(try setting.strokes(on: 0, in: pages) == [line])
        #expect(pages.selection.selection == nil)
    }

    @Test func aBoxTakesItsWritingToAnotherPage() async throws {
        let pages = try await setting.pages()
        let box = try setting.addBox(PageRect(x: 60, y: 60, width: 300, height: 200), in: pages)
        try setting.write(1, x: 120, y: 160, in: pages)
        try tap(60, 110, in: pages)
        pages.lasso.pen(.began, [try setting.place(210, 100, in: pages)])
        pages.lasso.pen(.moved, [try setting.place(400, 200, on: 1, in: pages)])
        pages.lasso.pen(.ended, [])
        #expect(try setting.shapes(in: pages).isEmpty)
        #expect(try setting.shapes(on: 1, in: pages).map(\.id) == [box.id])
        #expect(try setting.strokes(on: 1, in: pages).count == 1)
        #expect(pages.selection.selection?.shape?.id == box.id && pages.selection.selection?.all.strokes.count == 1)
    }

    /// The box was large enough for the writing for a while.
    @Test func anUndoneSizeLetsGoOfWriting() async throws {
        let pages = try await setting.pages()
        try setting.addBox(frame, in: pages)
        let line = try setting.write(1, x: 120, y: 300, in: pages)
        try tap(100, 110, in: pages)
        try drag(from: (300, 220), to: (400, 400), in: pages)
        #expect(pages.selection.selection?.all.strokes == [line.id])
        await pages.session.undo()
        pages.selection.refresh()
        pages.selection.perform(.delete)
        #expect(try setting.shapes(in: pages).isEmpty)
        #expect(try setting.strokes(on: 0, in: pages) == [line])
    }

    /// The writing is outside of the smaller box and inside of the one that comes back.
    @Test func writingComesBackWithTheSize() async throws {
        let pages = try await setting.pages()
        try setting.addBox(PageRect(x: 60, y: 60, width: 400, height: 300), in: pages)
        try setting.write(1, x: 120, y: 300, in: pages)
        try tap(60, 110, in: pages)
        try drag(from: (460, 360), to: (460, 200), in: pages)
        #expect(pages.selection.selection?.all.strokes.isEmpty == true)
        await pages.session.undo()
        pages.selection.refresh()
        try drag(from: (300, 100), to: (320, 100), in: pages)
        #expect(try setting.strokes(on: 0, in: pages).map(\.transform.e) == [20])
    }

    /// Someone undoes with the keyboard while the pen holds a handle.
    @Test func anUndoWhileSizingIsNotUndone() async throws {
        let pages = try await setting.pages()
        try setting.addBox(frame, in: pages)
        try tap(100, 110, in: pages)
        try drag(from: (300, 220), to: (400, 400), in: pages)
        pages.lasso.pen(.began, [try setting.place(406, 406, in: pages)])
        pages.lasso.pen(.moved, [try setting.place(500, 500, in: pages)])
        await pages.session.undo()
        pages.selection.refresh()
        #expect(!pages.selection.isHeld)
        #expect(try setting.shapes(in: pages).map(\.frame) == [frame])
        pages.lasso.pen(.ended, [try setting.place(500, 500, in: pages)])
        #expect(try setting.shapes(in: pages).map(\.frame) == [frame])
        await pages.session.redo()
        #expect(try setting.shapes(in: pages)[0].frame.width > 280)
    }

    /// Someone puts a box down on a note and moves it on.
    @Test func aBoxDoesNotPickUpWhatItWasPutOn() async throws {
        let pages = try await setting.pages()
        try setting.addBox(PageRect(x: 60, y: 60, width: 300, height: 100), in: pages)
        let note = try setting.write(1, x: 120, y: 300, in: pages)
        try tap(60, 110, in: pages)
        try drag(from: (200, 100), to: (200, 300), in: pages)
        try drag(from: (200, 280), to: (200, 500), in: pages)
        #expect(try setting.strokes(on: 0, in: pages) == [note])
    }

    @Test func theSameColorIsNoChange() async throws {
        let pages = try await setting.pages()
        try setting.addBox(frame, in: pages)
        try tap(100, 110, in: pages)
        pages.selection.perform(.recolor(0x0000_00FF))
        await pages.session.undo()
        #expect(try setting.shapes(in: pages).isEmpty)
    }

    @Test func theEraserRemovesAWholeShape() async throws {
        let pages = try await setting.pages()
        try setting.addBox(frame, in: pages)
        pages.tools.eraser = .partial
        let way = [try setting.place(90, 140, in: pages), try setting.place(110, 140, in: pages)]
        for expected in [1, 0] {
            pages.eraser.pen(.began, [way[0]])
            pages.eraser.pen(.ended, [way[1]])
            #expect(try setting.shapes(in: pages).count == expected)
            pages.tools.eraser = .wholeStrokes
        }
    }

    // MARK: Draw and hold

    private func sketch(_ corners: [(Double, Double)], in pages: PagesController) throws {
        let points = zip(corners, corners.dropFirst()).flatMap { start, end in
            (0...20).map { step in
                let part = Double(step) / 20
                return (start.0 + (end.0 - start.0) * part, start.1 + (end.1 - start.1) * part)
            }
        }
        let places = try points.map { try setting.place($0.0, $0.1, in: pages) }
        pages.sketch.pen(.began, Array(places.prefix(1)))
        pages.sketch.pen(.moved, Array(places.dropFirst()))
    }

    private let box = [(100.0, 100.0), (300, 104), (298, 220), (102, 218), (101, 103)]

    @Test func aRestingPenMakesAShape() async throws {
        let pages = try await setting.pages()
        try sketch(box, in: pages)
        for _ in 0..<200 where !pages.sketch.isHolding {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(pages.sketch.isHolding && pages.session.isPenDown)
        // A pen that is lifted moves a little.
        pages.sketch.pen(.moved, [try setting.place(103, 105, in: pages)])
        pages.sketch.pen(.ended, [try setting.place(103, 105, in: pages)])
        let shape = try #require(setting.shapes(in: pages).first)
        #expect(shape.kind == .rectangle(radius: 0) && shape.fill == nil)
        #expect(shape.stroke == LineStyle(color: PageColor(rgba: 0x1C22_30FF), width: 2.4))
        #expect(abs(shape.frame.width - 198) < 4 && abs(shape.frame.height - 117) < 4)
        #expect(try setting.strokes(on: 0, in: pages).isEmpty)
        #expect(!pages.session.isPenDown)

        await pages.session.undo()
        #expect(try setting.shapes(in: pages).isEmpty)
        #expect(try setting.strokes(on: 0, in: pages).count == 1)
        await pages.session.undo()
        #expect(try setting.strokes(on: 0, in: pages).isEmpty)
        await pages.session.redo()
        await pages.session.redo()
        #expect(try setting.shapes(in: pages) == [shape])
    }

    @Test func theSizeFollowsThePen() async throws {
        let pages = try await setting.pages()
        try sketch(box, in: pages)
        #expect(pages.sketch.makeShape())
        // A quick movement arrives as one long jump.
        pages.sketch.pen(.moved, [try setting.place(51, 71, in: pages)])
        pages.sketch.pen(.ended, [])
        let frame = try #require(setting.shapes(in: pages).first?.frame)
        // The opposite corner stays, and the held one moves as far as the pen.
        #expect(abs(frame.x + frame.width - 299) < 3 && abs(frame.y + frame.height - 219) < 3)
        #expect(abs(frame.width - 244) < 5 && abs(frame.height - 146) < 5)
    }

    /// The pen is still down when someone goes back to the library with the other hand.
    @Test func aHeldShapeIsSavedWhenTheNotebookCloses() async throws {
        let pages = try await setting.pages()
        try sketch(box, in: pages)
        #expect(pages.sketch.makeShape())
        #expect(await pages.session.finishWriting())
        #expect(try setting.shapes(in: pages).count == 1)
        // What the pen does then has no effect.
        pages.sketch.pen(.ended, [])
        #expect(try setting.shapes(in: pages).count == 1)
    }

    @Test func nothingIsMadeBesideThePage() async throws {
        let pages = try await setting.pages()
        try sketch(box.map { ($0.0 - 380, $0.1) }, in: pages)
        #expect(!pages.sketch.makeShape())
    }

    @Test func aCircleStaysACircle() async throws {
        let pages = try await setting.pages()
        let circle = (0...60).map { step in
            let angle = Double(step) / 60 * 2 * .pi
            return (200 + 60 * cos(angle), 200 + 60 * sin(angle))
        }
        try sketch(circle, in: pages)
        #expect(pages.sketch.makeShape())
        for x in [270.0, 330] { pages.sketch.pen(.moved, [try setting.place(x, 200, in: pages)]) }
        pages.sketch.pen(.ended, [])
        let shape = try #require(setting.shapes(in: pages).first)
        #expect(shape.kind == .ellipse && shape.frame.width == shape.frame.height && shape.frame.width > 150)
    }

    @Test func otherStrokesStayAsTheyAre() async throws {
        let pages = try await setting.pages()
        try sketch([(100, 100), (150, 180), (200, 100), (250, 180), (300, 100)], in: pages)
        #expect(!pages.sketch.makeShape())
        try sketch(box, in: pages)
        let highlighter = try #require(pages.tools.presets.first { $0.isHighlighter })
        pages.tools.tool = .pen(highlighter.id)
        #expect(!pages.sketch.makeShape())
        #expect(try setting.shapes(in: pages).isEmpty)
    }
}
