import XCTest

/// Typing into the set rows of a live workout.
final class SetEntryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Typing a decimal weight quickly must keep its decimal point. The row used to
    /// rewrite the field from the model a beat late and drop a just-typed ".".
    func testTypedDecimalWeightKeepsItsPoint() {
        let app = XCUIApplication.launchSeeded()
        app.buildCustomWorkout(searching: "Barbell Bench", rowPrefix: "Barbell Bench Press")
        app.buttons["Start Workout"].tap()
        app.openExercise("Barbell Bench Press")
        for (index, typed) in ["62.5", "102.5", "47.25"].enumerated() {
            let weight = app.weightFields.element(boundBy: index)
            XCTAssertTrue(weight.waitForExistence(timeout: 5))
            weight.clearAndType(typed)
            XCTAssertEqual(weight.value as? String, typed, "set \(index + 1)")
        }
        XCTAssertEqual(app.weightFields.element(boundBy: 0).value as? String, "62.5", "set 1 must keep its own weight")
    }
}
