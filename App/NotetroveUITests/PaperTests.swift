import XCTest

/// Pages of different sizes in one notebook.
final class PaperTests: EditorTestCase {
    @MainActor
    func testAPageCanHaveOtherPaper() {
        let app = launch()
        _ = createNotebook(in: app)
        let first = page("Page 1 of 1", in: app).frame
        XCTAssertGreaterThan(first.height, first.width)

        app.buttons["addPage"].firstMatch.press(forDuration: 1)
        app.buttons["Other Paper…"].firstMatch.tap()
        app.buttons["Landscape"].firstMatch.tap()
        app.buttons["addOtherPage"].firstMatch.tap()
        let second = page("Page 2 of 2", in: app)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(second.frame.width, second.frame.height)
        // A wide page doesn't make the others narrow.
        XCTAssertEqual(second.frame.width, first.width, accuracy: 2)

        // The next page is like the one before it.
        app.buttons["addPage"].firstMatch.tap()
        let third = page("Page 3 of 3", in: app)
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(third.frame.width, third.frame.height)
    }

    @MainActor
    func testANotebookCanHaveACustomSize() {
        let app = launch()
        app.buttons["add"].firstMatch.tap()
        XCTAssertTrue(app.textFields["notebookName"].waitForExistence(timeout: 5))
        app.textFields["notebookName"].tap()
        app.textFields["notebookName"].typeText("Test \(Int.random(in: 100_000...999_999))")
        app.buttons["paperSize"].firstMatch.tap()
        app.buttons["Custom"].firstMatch.tap()
        enter("200", in: app.textFields["Width"].firstMatch)
        XCTAssertFalse(app.buttons["createNotebook"].isEnabled)
        enter("10", in: app.textFields["Width"].firstMatch)
        enter("10", in: app.textFields["Height"].firstMatch)
        XCTAssertTrue(app.buttons["createNotebook"].isEnabled)
        app.buttons["createNotebook"].tap()
        expect("0 strokes", in: app)
        let square = page("Page 1 of 1", in: app).frame
        XCTAssertEqual(square.width, square.height, accuracy: 2)
        draw(from: CGVector(dx: 0.3, dy: 0.3), to: CGVector(dx: 0.6, dy: 0.32), in: app)
        expect("1 strokes", in: app)
    }

    /// Nothing covers the choices, whichever way the iPad is held.
    @MainActor
    func testEverythingCanBeSeenWhenANotebookIsCreated() {
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            let app = launch()
            app.buttons["add"].firstMatch.tap()
            XCTAssertTrue(app.textFields["notebookName"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            for choice in ["Ruled", "Blank", "Portrait", "Landscape"] {
                XCTAssertTrue(app.buttons[choice].firstMatch.isHittable, "\(choice) can't be tapped")
            }
        }
    }

    @MainActor
    private func enter(_ text: String, in field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        field.typeText(text + "\n")
    }
}
