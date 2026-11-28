import XCTest

final class HistoryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Logs one bench set at `weight` and finishes the workout through the summary.
    private func logAndFinish(_ app: XCUIApplication, weight: String) {
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0)
        field.clearAndType(weight)
        app.buttons.matching(identifier: "complete_set_button").element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        app.buttons["finish_workout_button"].tap()
        let complete = app.staticTexts["Workout Complete!"]
        XCTAssertTrue(complete.waitForExistence(timeout: 10), "completion summary should appear")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS \"couldn't be saved\"")).firstMatch.exists,
                       "a normal save shows no warning")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["build_your_own_button"].waitForExistence(timeout: 5))
    }

    /// Two workouts: history lists both, the second is a PR over the first,
    /// the Progress tab shows the heavier record, and history survives relaunch.
    func testHistoryRecordsAndRelaunch() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        logAndFinish(app, weight: "100")
        logAndFinish(app, weight: "135")
        app.tab("History")
        sleep(1)
        attachScreenshot(app, "history-two")
        attachHierarchy(app, "history-two-tree")
        app.tab("Progress")
        sleep(1)
        attachScreenshot(app, "progress")
        attachHierarchy(app, "progress-tree")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '135'")).firstMatch.exists,
                      "Progress should show the 135 lb record")

        app.terminate()
        app.launch()
        app.tab("History")
        sleep(1)
        attachScreenshot(app, "history-after-relaunch")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Custom Workout'")).count >= 2,
                      "both workouts should survive relaunch")
    }

    /// Undecodable stored history (argument domain): finishing a workout must not
    /// overwrite it. The runner checks the app's plist for "workout_history".
    func testUndecodableHistoryIsNotOverwritten() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launchArguments += ["-workout_history", "<6e6f7065>"]
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0)
        field.tap()
        field.typeText("100")
        app.buttons.matching(identifier: "complete_set_button").element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        app.buttons["finish_workout_button"].tap()
        sleep(3)
        attachScreenshot(app, "after-finish-unwritable")
        attachHierarchy(app, "after-finish-unwritable-tree")
        XCTAssertTrue(app.staticTexts["Workout Complete!"].exists)
        XCTAssertTrue(app.otherElements["workout_not_saved_warning"].exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS \"couldn't be saved\"")).firstMatch.exists,
                      "the lifter must be told the workout was not saved")
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap() }
        sleep(1)
        attachScreenshot(app, "after-dismiss-unwritable")
        app.terminate()
    }
}
