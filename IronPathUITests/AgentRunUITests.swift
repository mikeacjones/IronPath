import XCTest

/// Drives workout generation against the scripted mock model server
/// (scratchpad mockai/server.py). The runner script starts the server with a
/// scenario and passes TEST_RUNNER_AI_PROVIDER / TEST_RUNNER_AI_SCENARIO.
final class AgentRunUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testGenerateAgainstMockServer() {
        let env = ProcessInfo.processInfo.environment
        let provider = env["AI_PROVIDER"] ?? "anthropic"
        let scenario = env["AI_SCENARIO"] ?? "happy"

        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launchArguments += ["-ai_selected_provider", provider]
        app.launchEnvironment["IRONPATH_AI_BASE_URL"] = "http://127.0.0.1:8765"
        app.launchEnvironment["ANTHROPIC_API_KEY"] = "sk-ant-fake"
        app.launchEnvironment["OPENAI_API_KEY"] = "sk-fake"
        app.launch()
        app.completeOnboardingIfNeeded()
        app.tab("Workout")
        app.buttons["auto_generate_workout_button"].tap()

        // Wait for either a generated workout or an error alert.
        let start = app.buttons["Start Workout"]
        let alert = app.alerts.firstMatch
        let deadline = Date().addingTimeInterval(200)
        while Date() < deadline && !start.exists && !alert.exists { sleep(1) }
        attachScreenshot(app, "result-\(provider)-\(scenario)")
        attachHierarchy(app, "result-tree-\(provider)-\(scenario)")
        if alert.exists {
            print("ALERT-TEXT: \(alert.staticTexts.allElementsBoundByIndex.map(\.label))")
        }
        XCTAssertTrue(start.exists || alert.exists, "no result within 200 s")
    }
}

/// Single-request AI operations against the mock server (ops_good / ops_bad).
final class SingleRequestUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launchArguments += ["-ai_selected_provider", env["AI_PROVIDER"] ?? "anthropic"]
        app.launchEnvironment["IRONPATH_AI_BASE_URL"] = "http://127.0.0.1:8765"
        app.launchEnvironment["ANTHROPIC_API_KEY"] = "sk-ant-fake"
        app.launchEnvironment["OPENAI_API_KEY"] = "sk-fake"
        app.launch()
        app.completeOnboardingIfNeeded()
        return app
    }

    /// Replacement via the exercise card's More menu, then finish for calories + summary.
    func testReplacementThenCompletionSummary() {
        let app = launch()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.buttons["More"].firstMatch.tap()
        sleep(1)
        attachScreenshot(app, "more-menu")
        attachHierarchy(app, "more-menu-tree")
        let replace = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Replace'")).firstMatch
        if replace.waitForExistence(timeout: 3) {
            replace.tap()
            sleep(1)
            attachScreenshot(app, "replace-sheet")
            attachHierarchy(app, "replace-tree")
            let ai = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'AI'")).firstMatch
            if ai.waitForExistence(timeout: 3) {
                ai.tap()
                sleep(4)
                attachScreenshot(app, "after-ai-replace")
                attachHierarchy(app, "after-ai-replace-tree")
            }
        }
    }

    func testCompletionSummary() {
        let app = launch()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        let weight = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0)
        weight.tap()
        weight.typeText("100")
        app.buttons.matching(identifier: "complete_set_button").element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        app.buttons["finish_workout_button"].tap()
        sleep(5)
        attachScreenshot(app, "summary")
        attachHierarchy(app, "summary-tree")
        XCTAssertTrue(app.staticTexts["Workout Complete!"].exists, "completion summary should be on screen")
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        sleep(2)
        attachScreenshot(app, "after-dismiss")
        XCTAssertTrue(app.buttons["build_your_own_button"].waitForExistence(timeout: 3), "pending workout should be cleared")
        app.tab("History")
        sleep(1)
        attachScreenshot(app, "history")
        attachHierarchy(app, "after-finish-tree")
    }
}
