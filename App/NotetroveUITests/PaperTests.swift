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

    /// Two pages fit on the screen, and people write on both.
    @MainActor
    func testWritingOnEveryPageThatCanBeSeen() {
        let app = launch()
        _ = createNotebook(in: app)
        app.buttons["addPage"].firstMatch.press(forDuration: 1)
        app.buttons["Other Paper…"].firstMatch.tap()
        app.buttons["Landscape"].firstMatch.tap()
        app.buttons["addOtherPage"].firstMatch.tap()
        XCTAssertTrue(page("Page 2 of 2", in: app).waitForExistence(timeout: 5))
        app.buttons["addPage"].firstMatch.tap()
        let (upper, lower) = (page("Page 2 of 3", in: app), page("Page 3 of 3", in: app))
        XCTAssertTrue(lower.waitForExistence(timeout: 5))
        let screen = app.scrollViews["pages"].firstMatch.frame
        for page in [upper, lower] {
            for part in [0.6, 0.85] {
                let height = (page.frame.minY + page.frame.height * part - screen.minY) / screen.height
                draw(from: CGVector(dx: 0.35, dy: height), to: CGVector(dx: 0.6, dy: height), in: app)
            }
            expect("2 strokes", on: page)
        }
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
        let width = app.textFields["Width"].firstMatch
        enter("200\n", in: width)
        XCTAssertEqual(width.value as? String, "40")
        enter("10\n", in: width)
        // The size counts even if the field is still being edited.
        enter("10", in: app.textFields["Height"].firstMatch)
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
        field.typeText(text)
    }
}
