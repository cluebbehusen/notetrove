import XCTest

/// The whole way of a note, from an empty page to opening it again after the app was quit.
final class NotebookTests: EditorTestCase {
    @MainActor
    func testWritingSurvivesQuittingTheApp() {
        let app = launch()
        let title = createNotebook(in: app)

        draw(from: CGVector(dx: 0.2, dy: 0.2), to: CGVector(dx: 0.7, dy: 0.22), in: app)
        draw(from: CGVector(dx: 0.2, dy: 0.3), to: CGVector(dx: 0.7, dy: 0.32), in: app)
        draw(from: CGVector(dx: 0.2, dy: 0.4), to: CGVector(dx: 0.7, dy: 0.42), in: app)
        expect("3 strokes", in: app)

        app.buttons["eraser"].tap()
        draw(from: CGVector(dx: 0.4, dy: 0.26), to: CGVector(dx: 0.42, dy: 0.46), in: app)
        expect("1 strokes", in: app)
        app.buttons["undo"].tap()
        expect("3 strokes", in: app)
        app.buttons["redo"].tap()
        expect("1 strokes", in: app)

        app.terminate()
        app.launch()
        open(title, in: app)
        expect("1 strokes", in: app)
    }

    @MainActor
    func testSelectedStrokesCanBeMovedAndDeleted() {
        let app = launch()
        _ = createNotebook(in: app)
        draw(from: CGVector(dx: 0.4, dy: 0.3), to: CGVector(dx: 0.6, dy: 0.3), in: app)
        draw(from: CGVector(dx: 0.4, dy: 0.6), to: CGVector(dx: 0.6, dy: 0.6), in: app)
        expect("2 strokes", in: app)

        app.buttons["lasso"].tap()
        app.scrollViews["pages"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        let delete = app.buttons["deleteSelection"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        draw(from: CGVector(dx: 0.5, dy: 0.3), to: CGVector(dx: 0.5, dy: 0.45), in: app)
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        expect("2 strokes", in: app)
        delete.tap()
        expect("1 strokes", in: app)
        app.buttons["undo"].tap()
        expect("2 strokes", in: app)
    }

    @MainActor
    func testAStrokeBesideThePageIsNotKept() {
        let app = launch()
        _ = createNotebook(in: app)
        app.buttons["addPage"].tap()
        let second = page("Page 2 of 2", in: app)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        let pages = app.scrollViews["pages"].firstMatch
        let edge = second.frame.maxX - pages.frame.minX
        // The gutter on the right has to be wide enough to begin in.
        guard pages.frame.width - edge > 40 else { return }
        let start = CGVector(dx: (edge + 30) / pages.frame.width, dy: 0.5)
        draw(from: start, to: CGVector(dx: start.dx, dy: 0.7), in: app)
        draw(from: CGVector(dx: 0.3, dy: 0.5), to: CGVector(dx: 0.6, dy: 0.5), in: app)
        expect("1 strokes", on: second)
    }

    @MainActor
    func testANotebookCanBeDeleted() {
        let app = launch()
        let title = createNotebook(in: app)
        app.buttons["closeNotebook"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.press(forDuration: 1)
        app.buttons["Delete"].firstMatch.tap()
        app.buttons["Delete Notebook"].firstMatch.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 10))
    }

    /// An ordinary folder stands in for iCloud Drive, which the simulator doesn't have.
    @MainActor
    func testNotebooksCanBeMovedToTheCloud() {
        var app = launch()
        let title = createNotebook(in: app)
        draw(from: CGVector(dx: 0.2, dy: 0.2), to: CGVector(dx: 0.7, dy: 0.22), in: app)
        expect("1 strokes", in: app)
        app.buttons["closeNotebook"].tap()
        XCTAssertTrue(app.buttons["add"].firstMatch.waitForExistence(timeout: 10))
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-hasSeenTutorial", "YES", "-usesLocalFolderAsCloud", "YES"]
        app.launch()
        let offer = app.buttons["Move to iCloud Drive"].firstMatch
        if !offer.waitForExistence(timeout: 5) {
            // Someone who has used iCloud Drive before isn't asked, and finds this in the settings.
            showSettings(in: app)
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Move '")).firstMatch.tap()
        } else {
            offer.tap()
        }
        XCTAssertTrue(app.navigationBars["Settings"].firstMatch.waitForNonExistence(timeout: 5))
        let progress = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Moving notebooks to iCloud Drive'")).firstMatch
        XCTAssertTrue(progress.waitForNonExistence(timeout: 60))
        open(title, in: app)
        expect("1 strokes", in: app)
        app.buttons["closeNotebook"].tap()

        showSettings(in: app)
        XCTAssertTrue(app.staticTexts["iCloud Drive"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Move '")).firstMatch.exists)
    }

    @MainActor
    func testTutorialOpensOnceAndCanBeOpenedAgain() {
        let app = launch(["-hasSeenTutorial", "NO"])
        let close = app.buttons["closeTutorial"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        showSettings(in: app)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["tutorial"].firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPagesCanBeAdded() {
        let app = launch()
        _ = createNotebook(in: app)
        app.buttons["addPage"].tap()
        let second = page("Page 2 of 2", in: app)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        app.buttons["undo"].tap()
        XCTAssertTrue(second.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testWritingWhileZoomedInAndOnAnotherPage() {
        let app = launch()
        _ = createNotebook(in: app)
        let pages = app.scrollViews["pages"].firstMatch
        let width = page("Page 1 of 1", in: app).frame.width
        pages.pinch(withScale: 3, velocity: 2)
        XCTAssertGreaterThan(page("Page 1 of 1", in: app).frame.width, width * 1.2)
        expect("0 strokes", in: app)
        draw(from: CGVector(dx: 0.3, dy: 0.4), to: CGVector(dx: 0.7, dy: 0.45), in: app)
        draw(from: CGVector(dx: 0.3, dy: 0.5), to: CGVector(dx: 0.7, dy: 0.55), in: app)
        expect("2 strokes", in: app)

        app.buttons["addPage"].tap()
        let second = page("Page 2 of 2", in: app)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        draw(from: CGVector(dx: 0.3, dy: 0.5), to: CGVector(dx: 0.7, dy: 0.55), in: app)
        expect("1 strokes", on: second)
        // A stroke belongs to the page on which it was drawn, and to no other.
        app.buttons["undo"].tap()
        expect("0 strokes", on: second)
    }

    @MainActor
    func testToolsCanBeMovedAndChosenAtTheTip() {
        let app = launch(["-railEdge", "left", "-presetCount", "4"])
        _ = createNotebook(in: app)
        let window = app.windows.firstMatch.frame
        waitForRail(in: app) { $0.midX < 60 }
        dragRail(to: CGVector(dx: 0.8, dy: 0.5), in: app)
        waitForRail(in: app) { $0.midX > window.width - 60 }
        dragRail(to: CGVector(dx: 0.5, dy: 0.9), in: app)
        waitForRail(in: app) { $0.midY > window.height - 60 && $0.width > $0.height }

        openPalette(in: app)
        app.buttons["palette-Eraser"].tap()
        XCTAssertFalse(app.buttons["palette-Eraser"].exists)
        XCTAssertTrue(app.buttons["eraser"].isSelected)

        // Whatever touches the page closes the palette, and writes at the same time.
        openPalette(in: app)
        app.buttons["palette-Black pen"].tap()
        openPalette(in: app)
        draw(from: CGVector(dx: 0.2, dy: 0.2), to: CGVector(dx: 0.7, dy: 0.22), in: app)
        expect("1 strokes", in: app)
        XCTAssertFalse(app.buttons["palette-Eraser"].exists)
    }

    @MainActor
    func testTheSettingsOpenFromTheLibrary() {
        let app = launch()
        XCTAssertTrue(app.buttons["add"].firstMatch.waitForExistence(timeout: 10))
        showSettings(in: app)
        XCTAssertTrue(app.buttons["Choose Another Folder…"].firstMatch.exists)
    }

    // MARK: The rail

    @MainActor
    private func dragRail(to target: CGVector, in app: XCUIApplication) {
        app.otherElements["rail"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: target))
    }

    /// The rail moves to its place in an animation.
    @MainActor
    private func waitForRail(in app: XCUIApplication, line: UInt = #line, _ isInPlace: @escaping (CGRect) -> Bool) {
        let rail = app.otherElements["rail"].firstMatch
        let end = Date(timeIntervalSinceNow: 5)
        while !isInPlace(rail.frame), Date() < end {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        XCTAssertTrue(isInPlace(rail.frame), "the rail is at \(rail.frame)", line: line)
    }
}
