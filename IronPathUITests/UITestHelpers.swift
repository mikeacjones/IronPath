import XCTest

/// Shared steps for driving IronPath in the simulator.
///
/// Every launch here passes `-uiTesting`, so the app runs on throwaway storage
/// and starts empty each time. `seeded` adds a profile and plan (and optionally a
/// week of history) so a test can start past onboarding.
extension XCUIApplication {
    static func ironPath(seeded: Bool = true, history: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if seeded { app.launchArguments.append("-seedOnboarded") }
        if seeded && history { app.launchArguments.append("-seedHistory") }
        return app
    }

    /// A fresh install asks for notification permission over the first screen.
    /// Answer it up front; left alone it swallows the first taps of the test.
    func dismissNotificationPromptIfShown(timeout: TimeInterval = 2) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: timeout) { allow.tap() }
    }

    func tab(_ name: String) {
        tabBars.buttons[name].tap()
    }

    /// Opens the Log Sets sheet for an exercise card in a pending or live workout.
    func openExercise(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let card = buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'sets'", name)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), file: file, line: line)
        card.tap()
    }

    var weightFields: XCUIElementQuery {
        textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'"))
    }

    var repsFields: XCUIElementQuery {
        textFields.matching(NSPredicate(format: "placeholderValue == 'Reps'"))
    }

    var completeSetButtons: XCUIElementQuery {
        buttons.matching(identifier: "complete_set_button")
    }
}

extension XCTestCase {
    func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func attachHierarchy(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
