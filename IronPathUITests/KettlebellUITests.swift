import XCTest

final class KettlebellUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Enable kettlebells, open the kettlebell editor and throw bad input at it.
    func testKettlebellEditorRejectsBadInput() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()

        // Turn kettlebells on for the active gym.
        app.tab("Profile")
        app.buttons["Edit"].firstMatch.tap()
        let toggle = app.switches["Kettlebells"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        if (toggle.value as? String) == "0" { toggle.switches.firstMatch.tap() }
        app.buttons["Save"].tap()

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Equipment Settings'")).firstMatch.tap()
        let link = app.buttons["kettlebell_settings_link"].firstMatch
        for _ in 0..<4 where !link.exists { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Equipment Settings should link to kettlebells")
        link.tap()
        sleep(1)
        attachScreenshot(app, "kettlebells-initial")
        attachHierarchy(app, "kettlebells-initial-tree")

        let field = app.textFields["kettlebell_add_field"].firstMatch
        let add = app.buttons["kettlebell_add_button"].firstMatch
        for _ in 0..<5 where !field.exists { app.swipeUp() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        for bad in ["0", "-4", "abc", "1000"] {
            field.clearAndType(bad)
            if add.isEnabled { add.tap() }
            sleep(1)
        }
        attachScreenshot(app, "after-bad-input")
        attachHierarchy(app, "after-bad-input-tree")
        for bad in ["-4", "1000", "1,000"] {
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", bad)).firstMatch.exists,
                           "\(bad) must not be added")
        }

        field.clearAndType("27")
        add.tap()
        field.clearAndType("27")
        if add.isEnabled { add.tap() }
        sleep(1)
        attachScreenshot(app, "after-27-twice")
        attachHierarchy(app, "after-27-tree")
        XCTAssertTrue(app.staticTexts["That kettlebell is already in the list."].exists, "a duplicate is refused")
        app.buttons["Done"].firstMatch.tap()      // dismiss keyboard / sheet
        sleep(1)
        let reopen = app.buttons["kettlebell_settings_link"].firstMatch
        XCTAssertTrue(reopen.label.contains("27"), "summary should list 27: \(reopen.label)")
        XCTAssertEqual(reopen.label.components(separatedBy: "27").count - 1, 1, "27 listed once: \(reopen.label)")

        // Relaunch: the list must persist.
        app.terminate()
        app.launch()
        app.tab("Profile")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Equipment Settings'")).firstMatch.tap()
        for _ in 0..<4 where !link.exists { app.swipeUp() }
        attachScreenshot(app, "after-relaunch")
        XCTAssertTrue(link.label.contains("27"), "the custom 27 should survive relaunch: \(link.label)")
    }
}
