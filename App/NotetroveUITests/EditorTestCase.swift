import XCTest

/// What the tests of the editor have in common.
class EditorTestCase: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func openPalette(in app: XCUIApplication) {
        app.navigationBars.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test '")).firstMatch.tap()
        app.buttons["Show Pencil Palette"].firstMatch.tap()
        XCTAssertTrue(app.buttons["palette-Eraser"].waitForExistence(timeout: 3))
    }

    @MainActor
    func page(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.otherElements.matching(identifier: "page").matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    @MainActor
    func launch(_ settings: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The simulator has no Pencil. A test before can have moved the library or chosen other paper.
        app.launchArguments =
            [
                "-hasSeenTutorial", "YES", "-drawsWithFinger", "YES", "-currentLibrary", "On My iPad", "-newPaper",
                "usual",
            ]
            + settings
        app.launch()
        return app
    }

    @MainActor
    func createNotebook(in app: XCUIApplication) -> String {
        let title = "Test \(Int.random(in: 100_000...999_999))"
        app.buttons["add"].firstMatch.tap()
        let name = app.textFields["notebookName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(title)
        app.buttons["createNotebook"].tap()
        XCTAssertTrue(app.buttons["closeNotebook"].waitForExistence(timeout: 10))
        expect("0 strokes", in: app)
        return title
    }

    @MainActor
    func showSettings(in app: XCUIApplication) {
        showSidebar(in: app)
        app.buttons["settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].firstMatch.waitForExistence(timeout: 5))
    }

    /// The sidebar is hidden on a small iPad.
    @MainActor
    func showSidebar(in app: XCUIApplication) {
        let settings = app.buttons["settings"].firstMatch
        if !settings.waitForExistence(timeout: 3) || !settings.isHittable {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }

    /// Replaces what is in the text field of a dialog.
    @MainActor
    func enter(_ name: String, confirming button: String, in app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let field = alert.textFields.firstMatch
        field.tap()
        if let old = field.value as? String, old != "Name" {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(name)
        alert.buttons[button].tap()
    }

    @MainActor
    func open(_ title: String, in app: XCUIApplication) {
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
    }

    @MainActor
    func draw(from start: CGVector, to end: CGVector, in app: XCUIApplication) {
        let pages = app.scrollViews["pages"].firstMatch
        pages.coordinate(withNormalizedOffset: start)
            .press(
                forDuration: 0.05,
                thenDragTo: pages.coordinate(withNormalizedOffset: end),
                withVelocity: 400,
                thenHoldForDuration: 0
            )
    }

    @MainActor
    func expect(_ value: String, in app: XCUIApplication, line: UInt = #line) {
        expect(value, on: app.otherElements.matching(identifier: "page").firstMatch, line: line)
    }

    @MainActor
    func expect(_ value: String, on page: XCUIElement, line: UInt = #line) {
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: page)
        let result = XCTWaiter().wait(for: [matches], timeout: 6)
        XCTAssertEqual(result, .completed, "expected \(value), found \(page.value ?? "nothing")", line: line)
    }
}
