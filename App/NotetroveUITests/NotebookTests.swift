import XCTest

final class NotebookTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testANewNotebookAppearsInTheLibrary() {
        let app = XCUIApplication()
        app.launch()
        let title = "Test \(Int.random(in: 1000...9999))"
        app.buttons["add"].firstMatch.tap()
        let name = app.textFields["notebookName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText(title)
        app.buttons["createNotebook"].tap()
        let close = app.buttons["closeNotebook"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
    }
}
