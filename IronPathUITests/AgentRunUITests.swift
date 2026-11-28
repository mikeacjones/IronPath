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
