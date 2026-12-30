import XCTest

/// Folders in the sidebar.
final class FolderTests: EditorTestCase {
    @MainActor
    func testFoldersCanBeAddedRenamedMovedAndDeleted() {
        let app = launch()
        let name = "Folder \(Int.random(in: 100_000...999_999))"
        XCTAssertTrue(app.buttons["add"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["add"].firstMatch.press(forDuration: 1)
        app.buttons["New Folder"].firstMatch.tap()
        enter(name, confirming: "Add", in: app)
        // The new folder is shown, and a notebook goes there.
        XCTAssertTrue(app.navigationBars[name].firstMatch.waitForExistence(timeout: 5))
        let title = createNotebook(in: app)
        app.buttons["closeNotebook"].tap()
        XCTAssertTrue(card(title, in: app).waitForExistence(timeout: 10))

        choose("Rename", for: name, in: app)
        enter(name + " B", confirming: "Rename", in: app)
        XCTAssertTrue(row(name + " B", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(card(title, in: app).waitForExistence(timeout: 5))

        choose("New Folder", for: name + " B", in: app)
        enter(name + " Inside", confirming: "Add", in: app)
        XCTAssertTrue(row(name + " Inside", in: app).waitForExistence(timeout: 5))

        choose("Delete", for: name + " B", in: app)
        XCTAssertTrue(app.buttons["Delete Folder"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'It contains 1 notebook.'")).firstMatch
                .exists
        )
        app.buttons["Delete Folder"].firstMatch.tap()
        XCTAssertTrue(row(name + " B", in: app).waitForNonExistence(timeout: 5))
        XCTAssertFalse(row(name + " Inside", in: app).exists)
        XCTAssertFalse(card(title, in: app).exists)
    }

    @MainActor
    private func row(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.cells.containing(NSPredicate(format: "label == %@", name)).firstMatch
    }

    @MainActor
    private func card(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    @MainActor
    private func choose(_ action: String, for folder: String, in app: XCUIApplication) {
        showSidebar(in: app)
        XCTAssertTrue(row(folder, in: app).waitForExistence(timeout: 5))
        row(folder, in: app).press(forDuration: 1)
        let button = app.buttons[action].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }

    @MainActor
    private func enter(_ name: String, confirming button: String, in app: XCUIApplication) {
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
}
