import XCTest

/// End-to-end tests for the unified HistoricalWorkoutEditorView covering both
/// adding a new historical workout at a kilogram gym and editing an existing workout.
final class HistoricalWorkoutEditorUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Adding a historical workout while the active gym uses kilograms saves the workout in kg.
    func testAddHistoricalWorkoutAtKilogramGymSavesInKilograms() {
        let app = XCUIApplication.launchSeeded()
        app.setGymUnitToKilograms()

        app.tab("History")
        let addMenu = app.buttons["add_workout_menu"]
        XCTAssertTrue(addMenu.waitForExistence(timeout: 5))
        addMenu.tap()

        let addWorkout = app.buttons["Add Workout"]
        XCTAssertTrue(addWorkout.waitForExistence(timeout: 5))
        addWorkout.tap()

        XCTAssertTrue(app.navigationBars["Add Workout"].waitForExistence(timeout: 5))

        let nameField = app.textFields["Workout Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Kg Manual Session\n")

        let addExercise = app.buttons["Add Exercise"]
        XCTAssertTrue(addExercise.waitForExistence(timeout: 5))
        addExercise.tap()

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Barbell Bench")

        let benchRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Barbell Bench Press'")).firstMatch
        XCTAssertTrue(benchRow.waitForExistence(timeout: 5))
        benchRow.tap()

        // Selecting an exercise opens ExerciseDetailSheet automatically.
        let weightField = app.weightFields.element(boundBy: 0)
        XCTAssertTrue(weightField.waitForExistence(timeout: 5))
        weightField.tap()
        weightField.typeText("80")

        // Verify the set editor displays kg, not lbs.
        let sheetLabels = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(sheetLabels.contains { $0.contains("kg") }, "expected kg unit in historical set entry, got \(sheetLabels)")
        XCTAssertFalse(sheetLabels.contains { $0.contains("lbs") }, "historical set entry at kg gym should not show lbs, got \(sheetLabels)")

        let doneButton = app.buttons["Done"].firstMatch
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()

        XCTAssertTrue(app.navigationBars["Add Workout"].waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot(app, "historical-editor-add-kg")

        let saveButton = app.buttons["Save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        XCTAssertTrue(saveButton.isEnabled)
        saveButton.tap()

        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))

        let savedRow = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kg Manual Session'")).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5))
        if !savedRow.isHittable { app.swipeUp() }
        savedRow.tap()

        XCTAssertTrue(app.navigationBars["Kg Manual Session"].waitForExistence(timeout: 5))
        let detailLabels = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(detailLabels.contains { $0.contains("80 kg") }, "expected saved workout weight in kg, got \(detailLabels)")
        XCTAssertFalse(detailLabels.contains { $0.contains("lbs") }, "saved kg workout should not display lbs, got \(detailLabels)")
        attachScreenshot(app, "historical-detail-saved-kg")
    }

    /// Editing an existing pounds workout after switching the gym to kilograms preserves pounds and saves edits.
    func testEditHistoricalWorkoutPreservesUnitAndChanges() {
        let app = XCUIApplication.launchSeeded(history: true)
        app.setGymUnitToKilograms()

        app.tab("History")
        let historyRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout_history_row_'")).firstMatch
        XCTAssertTrue(historyRow.waitForExistence(timeout: 5))
        if !historyRow.isHittable { app.swipeUp() }
        historyRow.tap()

        let editButton = app.buttons["Edit"].firstMatch
        XCTAssertTrue(editButton.waitForExistence(timeout: 5))
        editButton.tap()

        XCTAssertTrue(app.navigationBars["Edit Workout"].waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot(app, "historical-editor-edit-lbs")

        let nameField = app.textFields["Workout Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.clearAndType("Edited Pounds Session\n")

        let deloadSwitch = app.switches["Deload Workout"]
        XCTAssertTrue(deloadSwitch.waitForExistence(timeout: 3))
        deloadSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(deloadSwitch.value as? String, "1", "Deload Workout switch should be toggled on")

        let saveButton = app.buttons["Save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()

        XCTAssertTrue(app.navigationBars["Edited Pounds Session"].waitForExistence(timeout: 5))
        let detailLabels = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(detailLabels.contains("Deload Workout"), "expected edited deload banner, got \(detailLabels)")
        XCTAssertTrue(detailLabels.contains { $0.contains("lbs") }, "edited pounds workout must keep lbs unit, got \(detailLabels)")
        XCTAssertFalse(detailLabels.contains { $0.contains("kg") }, "edited pounds workout must not switch to kg, got \(detailLabels)")
    }
}
