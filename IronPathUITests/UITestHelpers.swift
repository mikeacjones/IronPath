import XCTest

/// Shared steps for driving IronPath in the simulator.
///
/// The tests expect a fresh install (run `xcrun simctl uninstall <device> com...IronPath`
/// first) so the app starts at onboarding.
extension XCUIApplication {
    /// Launches with an optional locale, e.g. "de_DE" for a comma-decimal device.
    static func ironPath(locale: String? = nil, language: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        if let language { app.launchArguments += ["-AppleLanguages", "(\(language))"] }
        if let locale { app.launchArguments += ["-AppleLocale", locale] }
        return app
    }

    /// Walks onboarding if it is showing. Picks barbell, dumbbells and cables.
    func completeOnboardingIfNeeded(name: String = "Tester", file: StaticString = #filePath, line: UInt = #line) {
        let next = buttons["Next"]
        guard next.waitForExistence(timeout: 5) else { return }   // already onboarded

        next.tap()                                                 // welcome
        let nameField = textFields["Enter your name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3), file: file, line: line)
        nameField.tap()
        nameField.typeText(name)
        next.tap()                                                 // name
        next.tap()                                                 // fitness level
        // Goals: tap the first goal button visible.
        let goal = buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Muscle' OR label CONTAINS[c] 'Strength'")).firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 3), file: file, line: line)
        goal.tap()
        next.tap()                                                 // goals
        next.tap()                                                 // program
        next.tap()                                                 // schedule
        next.tap()                                                 // gym name
        for equipment in ["Barbell", "Dumbbells", "Cable"] {
            let card = buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", equipment)).firstMatch
            if card.waitForExistence(timeout: 2) { card.tap() }
        }
        next.tap()                                                 // equipment
        let start = buttons["Get Started"]
        XCTAssertTrue(start.waitForExistence(timeout: 3), file: file, line: line)
        start.tap()
        XCTAssertTrue(tabBars.buttons["Workout"].waitForExistence(timeout: 5), file: file, line: line)
    }

    func tab(_ name: String) {
        tabBars.buttons[name].tap()
    }

    /// Build Your Own → add one library exercise (by its row label) → Start Workout.
    func startCustomWorkout(with exerciseRowLabel: String, file: StaticString = #filePath, line: UInt = #line) {
        tab("Workout")
        let build = buttons["build_your_own_button"]
        XCTAssertTrue(build.waitForExistence(timeout: 5), file: file, line: line)
        build.tap()
        buttons["Add Exercise"].firstMatch.tap()
        let row = buttons[exerciseRowLabel]
        XCTAssertTrue(row.waitForExistence(timeout: 5), file: file, line: line)
        row.tap()
        let start = buttons["Start Workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5), file: file, line: line)
        start.tap()
        XCTAssertTrue(buttons["finish_workout_button"].waitForExistence(timeout: 5), file: file, line: line)
    }

    /// Profile tab → edit active gym → Kilograms → Save.
    func setGymUnitToKilograms(file: StaticString = #filePath, line: UInt = #line) {
        tab("Profile")
        buttons["Edit"].firstMatch.tap()
        let kg = buttons["Kilograms (kg)"]
        XCTAssertTrue(kg.waitForExistence(timeout: 5), file: file, line: line)
        kg.tap()
        buttons["Save"].tap()
        XCTAssertTrue(buttons["Edit"].firstMatch.waitForExistence(timeout: 5), file: file, line: line)
    }

    /// Opens the Log Sets sheet for an exercise card in the active workout.
    func openExercise(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let card = buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'sets'", name)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), file: file, line: line)
        card.tap()
        // Superset sheets have no "Log Sets" title; wait for the set rows instead.
        XCTAssertTrue(buttons["complete_set_button"].firstMatch.waitForExistence(timeout: 5), file: file, line: line)
    }

    /// Taps Finish (or Finish Early) and confirms any dialog/summary.
    func finishWorkout() {
        buttons["finish_workout_button"].tap()
        for label in ["Finish Workout", "Finish", "Save", "Done", "Save Workout"] {
            let b = buttons[label]
            if b.waitForExistence(timeout: 2) { b.tap() }
        }
    }
}

extension XCUIElement {
    func clearAndType(_ text: String) {
        tap()
        if let current = value as? String, !current.isEmpty {
            // Select everything, then type over it.
            doubleTap()
            let selectAll = XCUIApplication().menuItems["Select All"]
            if selectAll.waitForExistence(timeout: 1) { selectAll.tap() }
            typeText(XCUIKeyboardKey.delete.rawValue)
        }
        typeText(text)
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
