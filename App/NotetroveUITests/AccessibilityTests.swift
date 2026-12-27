import XCTest

/// Apple's audit of every screen for VoiceOver and for targets that are too small. The checks for contrast and text sizes
/// are left out, because they report the system's own toolbar buttons.
final class AccessibilityTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    @MainActor
    func testEveryScreen() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hasSeenTutorial", "NO", "-drawsWithFinger", "YES", "-currentLibrary", "On My iPad"]
        app.launch()
        XCTAssertTrue(app.buttons["closeTutorial"].waitForExistence(timeout: 10))
        try audit(app, "tutorial")
        app.buttons["closeTutorial"].tap()
        XCTAssertTrue(app.buttons["add"].firstMatch.waitForExistence(timeout: 10))
        try audit(app, "library")

        app.buttons["add"].firstMatch.tap()
        let name = app.textFields["notebookName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        try audit(app, "new notebook")
        name.tap()
        name.typeText("Audit \(Int.random(in: 1000...9999))")
        app.buttons["createNotebook"].tap()
        XCTAssertTrue(app.buttons["eraser"].waitForExistence(timeout: 10))
        try audit(app, "editor")

        app.buttons["Black pen"].firstMatch.tap()
        try audit(app, "pen settings")
        app.scrollViews["pages"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()

        app.buttons["showPages"].tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 5))
        try audit(app, "pages")
    }

    @MainActor
    private func audit(_ app: XCUIApplication, _ screen: String) throws {
        // On a new device, the system's keyboard has empty suggestions, and these are buttons without a name.
        let keyboard = app.keyboards.firstMatch
        let ignored = keyboard.exists ? keyboard.frame.insetBy(dx: 0, dy: -60) : .null
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
            if let element = issue.element, ignored.contains(element.frame) { return true }
            XCTFail("\(screen): \(issue.compactDescription) \(issue.element?.description ?? "")")
            return true
        }
    }
}
