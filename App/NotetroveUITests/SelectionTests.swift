import XCTest

/// Moving selected strokes from one page to another.
final class SelectionTests: EditorTestCase {
    @MainActor
    func testASelectionCanBeDraggedToAnotherPage() {
        let app = launchWithPages(2)
        let (first, second) = (page("Page 1 of 2", in: app), page("Page 2 of 2", in: app))
        draw(from: CGVector(dx: 0.3, dy: 0.6), to: CGVector(dx: 0.6, dy: 0.62), in: app)
        draw(from: CGVector(dx: 0.3, dy: 0.7), to: CGVector(dx: 0.6, dy: 0.72), in: app)
        expect("2 strokes", on: first)

        app.buttons["lasso"].tap()
        let pages = app.scrollViews["pages"].firstMatch
        let stroke = pages.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.71))
        stroke.tap()
        XCTAssertTrue(app.buttons["deleteSelection"].waitForExistence(timeout: 3))
        // Only the top of the second page can be seen.
        let target = pages.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: pages.frame.width * 0.45, dy: second.frame.minY - pages.frame.minY + 60))
        stroke.press(forDuration: 0.05, thenDragTo: target, withVelocity: 300, thenHoldForDuration: 0)
        expect("1 strokes", on: first)
        expect("1 strokes", on: second)
        // It is still selected there.
        app.buttons["deleteSelection"].tap()
        expect("0 strokes", on: second)
        app.buttons["undo"].tap()
        expect("1 strokes", on: second)
        app.buttons["undo"].tap()
        expect("2 strokes", on: first)
        expect("0 strokes", on: second)
    }

    /// The page it goes to can't be seen in the beginning.
    @MainActor
    func testPagesScrollWhileASelectionIsHeldAtTheEdge() {
        let app = launchWithPages(4)
        draw(from: CGVector(dx: 0.3, dy: 0.4), to: CGVector(dx: 0.6, dy: 0.42), in: app)
        expect("1 strokes", on: page("Page 1 of 4", in: app))
        app.buttons["lasso"].tap()
        let pages = app.scrollViews["pages"].firstMatch
        let stroke = pages.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.41))
        stroke.tap()
        XCTAssertTrue(app.buttons["deleteSelection"].waitForExistence(timeout: 3))
        stroke.press(
            forDuration: 0.05,
            thenDragTo: pages.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.985)),
            withVelocity: 600,
            thenHoldForDuration: 3
        )
        let far = app.otherElements.matching(identifier: "page")
            .matching(NSPredicate(format: "value == '1 strokes' AND label IN {'Page 3 of 4', 'Page 4 of 4'}"))
        XCTAssertTrue(far.firstMatch.waitForExistence(timeout: 5))
        app.buttons["undo"].tap()
        expect("1 strokes", on: page("Page 1 of 4", in: app))
    }

    /// A new notebook with empty pages, at the first one.
    @MainActor
    private func launchWithPages(_ count: Int) -> XCUIApplication {
        let app = launch()
        _ = createNotebook(in: app)
        for number in 2...count {
            app.buttons["addPage"].firstMatch.tap()
            XCTAssertTrue(page("Page \(number) of \(number)", in: app).waitForExistence(timeout: 5))
        }
        app.buttons["showPages"].tap()
        app.buttons["Page 1"].firstMatch.tap()
        XCTAssertTrue(page("Page 1 of \(count)", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForNonExistence(timeout: 5))
        return app
    }
}
