import XCTest

final class KettlebellUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Open the kettlebell editor, throw bad input at it, add a real weight and
    /// check the settings summary lists it once.
    func testKettlebellEditorRejectsBadInputAndKeepsAGoodWeight() {
        let app = XCUIApplication.launchSeeded()
        app.tab("Profile")
        let settings = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Equipment Settings'")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let link = app.buttons["kettlebell_settings_link"].firstMatch
        for _ in 0..<4 where !link.exists { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Equipment Settings should link to kettlebells")
        XCTAssertTrue(link.label.contains("Standard:"), "nothing configured yet: \(link.label)")
        link.tap()
        sleep(1)
        attachScreenshot(app, "kettlebells-initial")

        let field = app.textFields["kettlebell_add_field"].firstMatch
        let add = app.buttons["kettlebell_add_button"].firstMatch
        for _ in 0..<5 where !field.exists { app.swipeUp() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(add.isEnabled, "nothing typed yet")
        for bad in ["0", "1000"] {
            field.clearAndType(bad)
            add.tap()
            usleep(500_000)
        }
        attachScreenshot(app, "kettlebells-after-bad-input")
        XCTAssertTrue(app.staticTexts["That is heavier than any kettlebell."].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1,000' OR label BEGINSWITH '1000'")).firstMatch.exists,
                       "1000 must not be added")

        field.clearAndType("27")
        add.tap()
        field.clearAndType("27")
        add.tap()
        usleep(500_000)
        attachScreenshot(app, "kettlebells-after-27-twice")
        XCTAssertTrue(app.staticTexts["That kettlebell is already in the list."].exists, "a duplicate is refused")

        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        attachScreenshot(app, "kettlebells-settings-summary")
        // The list itself is lazy and 27 is scrolled out of view, so check the summary.
        XCTAssertEqual(link.label.components(separatedBy: " 27,").count - 1, 1, "27 should be listed once: \(link.label)")
        XCTAssertFalse(link.label.contains("Standard:"), "the list is now the gym's own: \(link.label)")
    }
}
