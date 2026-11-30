import XCTest

/// Shared steps for driving IronPath in the simulator.
///
/// Every launch here passes `-uiTesting`, so the app runs on throwaway storage
/// and starts empty each time. `seeded` adds a profile and plan (and optionally a
/// week of history) so a test can start past onboarding.
extension XCUIApplication {
    /// `locale` sets number formatting only; the interface stays in English.
    static func ironPath(seeded: Bool = true, history: Bool = false, locale: String = "en_US") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-AppleLanguages", "(en)", "-AppleLocale", locale]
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

    /// Launches seeded past onboarding and waits for the tab bar.
    static func launchSeeded(history: Bool = false, locale: String = "en_US", file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication.ironPath(seeded: true, history: history, locale: locale)
        app.launch()
        app.dismissNotificationPromptIfShown()
        XCTAssertTrue(app.tabBars.buttons["Workout"].waitForExistence(timeout: 10), file: file, line: line)
        return app
    }

    /// Build Your Own with one library exercise, left on the preview with Start Workout showing.
    func buildCustomWorkout(searching text: String, rowPrefix: String, file: StaticString = #filePath, line: UInt = #line) {
        tab("Workout")
        buttons["build_your_own_button"].tap()
        buttons["Add Exercise"].firstMatch.tap()
        let search = searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), file: file, line: line)
        search.tap()
        search.typeText(text)
        let row = buttons.matching(NSPredicate(format: "label BEGINSWITH %@", rowPrefix)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), file: file, line: line)
        // Picking an exercise closes the picker. Start Workout also exists behind the open
        // picker, so wait for the picker itself to go, and tap again if the first tap landed
        // while the results were still settling under the keyboard.
        row.tap()
        if !search.waitForNonExistence(timeout: 3), row.exists {
            row.tap()
        }
        XCTAssertTrue(search.waitForNonExistence(timeout: 5), "the exercise picker should close", file: file, line: line)
        XCTAssertTrue(buttons["Start Workout"].waitForExistence(timeout: 5), file: file, line: line)
    }

    /// Profile tab: edit the active gym, choose kilograms, save.
    func setGymUnitToKilograms(file: StaticString = #filePath, line: UInt = #line) {
        tab("Profile")
        let edit = buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), file: file, line: line)
        edit.tap()
        let kg = buttons["Kilograms (kg)"]
        let save = buttons["Save"]
        XCTAssertTrue(kg.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(save.waitForExistence(timeout: 5), file: file, line: line)
        // A tap that lands while the sheet is still sliding in is dropped, so tap until it takes.
        for _ in 0..<3 where !kg.isSelected {
            kg.tap()
            usleep(400_000)
        }
        XCTAssertTrue(kg.isSelected, "Kilograms should be selected before saving", file: file, line: line)
        save.tap()
        if !save.waitForNonExistence(timeout: 3), save.exists {
            save.tap()
        }
        XCTAssertTrue(save.waitForNonExistence(timeout: 5), "the gym profile editor should close on Save", file: file, line: line)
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

extension XCUIElement {
    /// Replaces a text field's contents by deleting what is there, then typing.
    func clearAndType(_ text: String) {
        tap()
        if let current = value as? String, !current.isEmpty, current != placeholderValue {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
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
