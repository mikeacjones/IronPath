import XCTest

/// Calculators when the workout's unit and the gym's unit differ, and when a
/// target cannot be loaded.
final class EquipmentLoadUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// A workout built in lbs keeps lbs after the gym switches to kg, so the plate
    /// calculator must show the gym's kg bar and plates converted to lbs.
    func testPlateCalculatorInLbsWorkoutAtKgGym() {
        let app = XCUIApplication.launchSeeded()
        app.buildCustomWorkout(searching: "Barbell Bench", rowPrefix: "Barbell Bench Press")
        app.setGymUnitToKilograms()
        app.tab("Workout")
        app.buttons["Start Workout"].tap()
        app.openExercise("Barbell Bench Press")
        let weight = app.weightFields.element(boundBy: 0)
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        weight.tap()
        weight.typeText("135")
        app.buttons.matching(identifier: "circle.grid.2x2").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Plate Calculator"].waitForExistence(timeout: 3))
        sleep(1)
        attachScreenshot(app, "lbs-workout-kg-gym-plate-calculator")
        attachHierarchy(app, "lbs-workout-kg-gym-plate-calculator-tree")

        // 135 lbs is not a kg load: a 20 kg bar with 20 kg a side is 60 kg = 132.28 lbs.
        // The calculator must say so and show the kg plates in lbs, never "20 lbs x 2".
        let labels = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(labels.contains { $0.contains("Can't make 135 lbs exactly") && $0.contains("132.28 lbs") },
                      "expected the nearest loadable weight in lbs, got \(labels)")
        XCTAssertTrue(labels.contains("44.09 lbs"), "a 20 kg plate should read 44.09 lbs, got \(labels)")
        XCTAssertFalse(labels.contains("20 lbs"), "kg plates must not be labelled lbs")
        XCTAssertEqual(app.textFields.matching(NSPredicate(format: "value == '44.09'")).count, 1,
                       "the 20 kg bar should show as a custom 44.09 lbs bar")
        // Opening the calculator must not save anything for the exercise.
        XCTAssertFalse(labels.contains { $0.hasPrefix("Saved for") }, "opening the calculator saved a custom bar weight")
    }

    /// Same for a cable stack: a kg stack seen from a lbs workout.
    func testCableCalculatorInLbsWorkoutAtKgGym() {
        let app = XCUIApplication.launchSeeded()
        app.buildCustomWorkout(searching: "Cable Flyes", rowPrefix: "Cable Fl")
        app.setGymUnitToKilograms()
        app.tab("Workout")
        app.buttons["Start Workout"].tap()
        app.openExercise("Cable Fl")
        let weight = app.weightFields.element(boundBy: 0)
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        weight.tap()
        weight.typeText("50")
        app.buttons.matching(identifier: "slider.horizontal.3").firstMatch.tap()
        sleep(1)
        attachScreenshot(app, "lbs-workout-kg-gym-cable-calculator")
        attachHierarchy(app, "lbs-workout-kg-gym-cable-calculator-tree")

        // The stack is 40 x 2.5 kg. Pin 9 is 22.5 kg = 49.6 lbs, the nearest to 50 lbs.
        // Before the fix "50 lbs" was offered at pin 20, which is 50 kg.
        let selected = app.buttons.matching(NSPredicate(format: "label CONTAINS '49.6' AND label CONTAINS 'Pin 9'")).firstMatch
        XCTAssertTrue(selected.exists, "expected 49.6 lbs at pin 9")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '50,' AND label CONTAINS 'Pin 20'")).firstMatch.exists)
        selected.tap()
        let field = app.weightFields.element(boundBy: 0)
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "49.6")
        XCTAssertTrue(app.staticTexts["Pin 9"].waitForExistence(timeout: 2), "the row should show pin 9 for 49.6 lbs")
    }

    /// An unloadable target at a lbs gym: 101 lbs shows the nearest loadable weight.
    func testPlateCalculatorUnloadableTarget() {
        let app = XCUIApplication.launchSeeded()
        app.buildCustomWorkout(searching: "Barbell Bench", rowPrefix: "Barbell Bench Press")
        app.buttons["Start Workout"].tap()
        app.openExercise("Barbell Bench Press")
        let weight = app.weightFields.element(boundBy: 0)
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        weight.tap()
        weight.typeText("101")
        app.buttons.matching(identifier: "circle.grid.2x2").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Plate Calculator"].waitForExistence(timeout: 3))
        sleep(1)
        attachScreenshot(app, "plate-calculator-101")
        let labels = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(labels.contains { $0.contains("Can't make 101 lbs exactly") && $0.contains("100 lbs") },
                      "expected 100 lbs as the nearest loadable weight, got \(labels)")
        XCTAssertTrue(labels.contains("27.5 lbs"), "each side of 100 on a 45 bar is 27.5, got \(labels)")
    }

    /// A kg gym and a kg workout: kg bar presets and kg plates, no conversion noise.
    func testPlateCalculatorInKgWorkoutAtKgGym() {
        let app = XCUIApplication.launchSeeded()
        app.setGymUnitToKilograms()
        app.buildCustomWorkout(searching: "Barbell Bench", rowPrefix: "Barbell Bench Press")
        app.buttons["Start Workout"].tap()
        app.openExercise("Barbell Bench Press")
        let weight = app.weightFields.element(boundBy: 0)
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        weight.tap()
        weight.typeText("62.5")
        app.buttons.matching(identifier: "circle.grid.2x2").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Plate Calculator"].waitForExistence(timeout: 3))
        sleep(1)
        attachScreenshot(app, "kg-workout-kg-gym-plate-calculator")
        let labels = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(labels.contains("62.5 kg"), "got \(labels)")
        XCTAssertTrue(labels.contains("21.25 kg"), "each side of 62.5 on a 20 kg bar is 21.25, got \(labels)")
        XCTAssertTrue(labels.contains("20 kg") && labels.contains("1.25 kg"), "got \(labels)")
        XCTAssertFalse(labels.contains { $0.contains("exactly") }, "62.5 kg is loadable, got \(labels)")
        for preset in ["0", "10", "15", "20"] {
            XCTAssertTrue(app.buttons[preset].exists, "kg bar preset \(preset) missing")
        }
        XCTAssertFalse(app.buttons["45"].exists, "lbs bar presets must not show at a kg gym")
    }
}
