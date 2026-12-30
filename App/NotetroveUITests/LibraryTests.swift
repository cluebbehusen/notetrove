import XCTest

/// Changing between libraries. An ordinary folder stands in for iCloud Drive, which the simulator doesn't have.
final class LibraryTests: EditorTestCase {
    @MainActor
    func testLibrariesAreSeparateAndCanBeMovedToTheCloud() {
        let app = launch(["-usesLocalFolderAsCloud", "YES"])
        let number = Int.random(in: 100_000...999_999)
        let (first, second) = ("Library \(number) A", "Library \(number) B")
        addLibrary(first, in: app)
        let title = createNotebook(in: app)
        draw(from: CGVector(dx: 0.2, dy: 0.2), to: CGVector(dx: 0.7, dy: 0.22), in: app)
        expect("1 strokes", in: app)
        app.buttons["closeNotebook"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))

        addLibrary(second, in: app)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        choose(first, in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 5))

        choose("Move to iCloud Drive", in: app)
        let progress = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Moving notebooks to iCloud Drive'")).firstMatch
        XCTAssertTrue(progress.waitForNonExistence(timeout: 60))
        open(title, in: app)
        expect("1 strokes", in: app)
        app.buttons["closeNotebook"].tap()
        showSidebar(in: app)
        let switcher = app.buttons["library"].firstMatch
        XCTAssertEqual(switcher.label, "Library, \(first)")
        XCTAssertEqual(switcher.value as? String, "iCloud Drive · Up to date")
    }

    @MainActor
    private func addLibrary(_ name: String, in app: XCUIApplication) {
        choose("New Library", in: app)
        enter(name, confirming: "Add to This iPad", in: app)
        let shown = app.buttons.matching(identifier: "library")
            .matching(NSPredicate(format: "label == %@", "Library, \(name)")).firstMatch
        XCTAssertTrue(shown.waitForExistence(timeout: 5))
        hideSidebar(in: app)
    }

    @MainActor
    private func choose(_ action: String, in app: XCUIApplication) {
        showSidebar(in: app)
        app.buttons["library"].firstMatch.tap()
        let button = app.buttons[action].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }

    /// On a small iPad, the sidebar covers the notebooks.
    @MainActor
    private func hideSidebar(in app: XCUIApplication) {
        guard app.windows.firstMatch.frame.width < 800 else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()
    }
}
