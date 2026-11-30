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

    /// A comma-decimal device: a set weight, a new plate size and a cable add-on weight
    /// are all typed with a comma and must be read as decimals.
    func testCommaDecimalWeightsAreReadEverywhere() {
        let app = XCUIApplication.launchSeeded(locale: "de_DE")
        app.buildCustomWorkout(searching: "Barbell Bench", rowPrefix: "Barbell Bench Press")
        app.buttons["Start Workout"].tap()
        app.openExercise("Barbell Bench Press")
        let weight = app.weightFields.element(boundBy: 0)
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        weight.clearAndType("102,5")
        XCTAssertEqual(weight.value as? String, "102,5")

        // Plate calculator reads it as 102.5, not 1025.
        app.buttons.matching(identifier: "circle.grid.2x2").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Plate Calculator"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["102,5 lbs"].waitForExistence(timeout: 2), "total should read 102,5 lbs")
        attachScreenshot(app, "de-plate-calculator")

        // Add a 1,25 plate in the plate editor.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Available Plates'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Add Plate"].waitForExistence(timeout: 5))
        // The sheets underneath have their own Weight fields and plus buttons; the editor's are the last.
        let plateWeight = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).allElementsBoundByIndex.last!
        plateWeight.tap()
        plateWeight.typeText("1,25")
        app.buttons.matching(identifier: "plus.circle.fill").allElementsBoundByIndex.last!.tap()
        XCTAssertTrue(app.staticTexts["1,25 lbs"].waitForExistence(timeout: 3), "a 1,25 plate should be added")
        attachScreenshot(app, "de-plate-editor")
    }

    func testCommaDecimalCableAddOnWeight() {
        let app = XCUIApplication.launchSeeded(locale: "de_DE")
        app.tab("Profile")
        let settings = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Equipment Settings'")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let cable = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Default Cable Machine'")).firstMatch
        XCTAssertTrue(cable.waitForExistence(timeout: 5))
        cable.tap()
        let add = app.buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(add.isEnabled)
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).allElementsBoundByIndex.last!
        field.tap()
        field.typeText("1,25")
        XCTAssertTrue(add.isEnabled, "1,25 should be accepted as a weight")
        add.tap()
        sleep(1)
        attachScreenshot(app, "de-cable-editor")
        attachHierarchy(app, "de-cable-editor-tree")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1,25'")).firstMatch.exists,
                      "the 1,25 add-on weight should be listed")
    }
}
