import XCTest

/// Choosing covers for new notebooks and for those in the library.
final class CoverTests: EditorTestCase {
    @MainActor
    func testACoverCanBeChosenAndChanged() {
        let app = launch()
        let title = "Test \(Int.random(in: 100_000...999_999))"
        app.buttons["add"].firstMatch.tap()
        let name = app.textFields["notebookName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(title)
        let cover = app.buttons["cover"].firstMatch
        XCTAssertEqual(cover.value as? String, "First Page")
        cover.tap()
        app.buttons["Pine"].firstMatch.tap()
        XCTAssertTrue(cover.waitForExistence(timeout: 5))
        XCTAssertEqual(cover.value as? String, "Pine")
        app.buttons["createNotebook"].tap()
        XCTAssertTrue(app.buttons["closeNotebook"].waitForExistence(timeout: 10))
        app.buttons["closeNotebook"].tap()

        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        openCovers(of: card, in: app)
        XCTAssertTrue(app.buttons["Pine"].firstMatch.isSelected)
        app.buttons["First Page"].firstMatch.tap()
        XCTAssertTrue(app.buttons["First Page"].firstMatch.waitForNonExistence(timeout: 5))
        openCovers(of: card, in: app)
        XCTAssertTrue(app.buttons["First Page"].firstMatch.isSelected)
    }

    @MainActor
    private func openCovers(of card: XCUIElement, in app: XCUIApplication) {
        card.press(forDuration: 1)
        app.buttons["Cover"].firstMatch.tap()
        XCTAssertTrue(app.buttons["First Page"].firstMatch.waitForExistence(timeout: 5))
    }
}
