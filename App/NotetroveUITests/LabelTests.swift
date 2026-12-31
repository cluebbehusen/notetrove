import XCTest

/// Text on shapes and lines.
final class LabelTests: EditorTestCase {
    @MainActor
    func testALineCanHaveAText() {
        let app = launch()
        let title = createNotebook(in: app)
        let pages = app.scrollViews["pages"].firstMatch
        func place(_ x: Double, _ y: Double) -> XCUICoordinate {
            pages.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        // Held at its end, the stroke becomes a line.
        place(0.3, 0.3).press(forDuration: 0.05, thenDragTo: place(0.7, 0.3), withVelocity: 400, thenHoldForDuration: 1)
        expect("0 strokes, 1 line", in: app)
        app.buttons["lasso"].tap()
        place(0.4, 0.3).tap()
        app.buttons["Text"].firstMatch.tap()
        let label = app.textViews["label"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        label.typeText("sends orders")
        place(0.5, 0.45).tap()
        XCTAssertTrue(label.waitForNonExistence(timeout: 5))

        app.buttons["closeNotebook"].tap()
        open(title, in: app)
        expect("0 strokes, 1 line", in: app)
        app.buttons["lasso"].tap()
        place(0.4, 0.3).doubleTap()
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertEqual(label.value as? String, "sends orders")
        // What is being typed isn't lost when the notebook closes.
        label.typeText("to the store")
        app.buttons["closeNotebook"].tap()
        open(title, in: app)
        app.buttons["lasso"].tap()
        place(0.4, 0.3).doubleTap()
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertEqual(label.value as? String, "to the store")
    }
}
