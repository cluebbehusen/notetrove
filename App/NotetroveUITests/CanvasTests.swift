import XCTest

/// A canvas in a notebook.
final class CanvasTests: EditorTestCase {
    @MainActor
    func testACanvasHasNoEdges() {
        let app = launch()
        let title = createNotebook(in: app)
        app.buttons["addPage"].firstMatch.press(forDuration: 1)
        app.buttons["Canvas"].firstMatch.tap()
        let canvas = app.otherElements["canvas"].firstMatch
        expect("0 strokes", on: canvas)
        draw(from: CGVector(dx: 0.3, dy: 0.3), to: CGVector(dx: 0.6, dy: 0.35), in: app)
        draw(from: CGVector(dx: 0.3, dy: 0.7), to: CGVector(dx: 0.6, dy: 0.75), in: app)
        expect("2 strokes", on: canvas)

        // Someone zooms in and writes, and does the same when everything can be seen again.
        let pages = app.scrollViews["pages"].firstMatch
        pages.pinch(withScale: 3, velocity: 2)
        draw(from: CGVector(dx: 0.2, dy: 0.5), to: CGVector(dx: 0.7, dy: 0.5), in: app)
        expect("3 strokes", on: canvas)
        app.buttons["showEverything"].tap()
        draw(from: CGVector(dx: 0.1, dy: 0.2), to: CGVector(dx: 0.2, dy: 0.2), in: app)
        expect("4 strokes", on: canvas)
        app.buttons["undo"].tap()
        expect("3 strokes", on: canvas)
        app.buttons["redo"].tap()

        // Everything is still there after the notebook was closed, and the page before has got nothing.
        app.buttons["closeCanvas"].tap()
        let preview = app.buttons["Page 2 of 2"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        expect("4 strokes", on: preview)
        app.buttons["closeNotebook"].tap()
        open(title, in: app)
        expect("0 strokes", in: app)
        app.buttons["showPages"].tap()
        app.buttons["Page 2"].firstMatch.tap()
        expect("4 strokes", on: preview)
        preview.tap()
        expect("4 strokes", on: canvas)
    }
}
