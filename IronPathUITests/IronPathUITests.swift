import XCTest

final class IronPathUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testLaunch() {
        let app = XCUIApplication()
        app.launch()
    }

    /// Onboard, visit each tab, build a workout and open its exercise.
    func testExploreMainFlow() {
        let app = XCUIApplication.ironPath()
        app.launch()
        app.completeOnboardingIfNeeded()
        for tab in ["History", "Progress", "Profile", "Workout"] {
            app.tab(tab)
            attachScreenshot(app, "tab-\(tab)")
        }
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        attachScreenshot(app, "exercise")
        attachHierarchy(app, "exercise-tree")
    }

    /// Logs a decimal weight in the device's format and checks it survives
    /// completion, finishing and history. Run with a comma-decimal locale too.
    func testDecimalWeightSurvivesLoggingEnUS() {
        runDecimalWeightFlow(app: .ironPath(locale: "en_US", language: "en"), typed: "102.5", shown: "102.5")
    }

    func testDecimalWeightSurvivesLoggingDeDE() {
        // Language stays English so labels match; only number formatting changes.
        runDecimalWeightFlow(app: .ironPath(locale: "de_DE", language: "en"), typed: "102,5", shown: "102,5")
    }

    /// Adversarial input in the set row: garbage reps and weight must not mark
    /// a set complete with junk, and must not crash.
    func testGarbageSetInputDoesNotCrash() {
        let app = XCUIApplication.ironPath()
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        let weight = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0)
        weight.tap()
        weight.typeText("-5e3..")
        let reps = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Reps'")).element(boundBy: 0)
        reps.clearAndType("abc")
        app.buttons.matching(identifier: "complete_set_button").element(boundBy: 0).tap()
        sleep(1)
        attachScreenshot(app, "garbage-after-complete")
        attachHierarchy(app, "garbage-tree")
        XCTAssertTrue(app.staticTexts["Log Sets"].exists, "app should still be on the exercise sheet")
        let shown = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0).value as? String ?? ""
        XCTAssertFalse(shown.contains("-") || shown.contains("e"), "weight field kept garbage: \(shown)")
        let propagated = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 1).value as? String ?? ""
        XCTAssertFalse(propagated.contains("-"), "garbage propagated to set 2: \(propagated)")
    }

    private func runDecimalWeightFlow(app: XCUIApplication, typed: String, shown: String) {
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")

        let weight = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0)
        weight.tap()
        weight.typeText(typed)
        app.buttons.matching(identifier: "complete_set_button").element(boundBy: 0).tap()
        sleep(1)
        attachScreenshot(app, "after-complete")
        attachHierarchy(app, "after-complete-tree")
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0)
        XCTAssertEqual(field.value as? String, shown, "weight field after completing set")
        let next = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 1)
        XCTAssertEqual(next.value as? String, shown, "propagated weight in set 2")

        app.buttons["Done"].tap()
        app.finishWorkout()
        app.tab("History")
        sleep(1)
        attachScreenshot(app, "history")
        attachHierarchy(app, "history-tree")
    }
}

final class EquipmentLoadUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// lbs gym: an unloadable target (101) and a decimal (102.5).
    func testPlateCalculatorUnloadableTargetLbs() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        for (i, typed) in ["101", "102.5", "47"].enumerated() {
            let weight = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: i)
            weight.clearAndType(typed)
            app.buttons.matching(identifier: "circle.grid.2x2").element(boundBy: i).tap()
            sleep(1)
            attachScreenshot(app, "plate-calc-lbs-\(typed)")
            app.buttons["Done"].firstMatch.tap()
            sleep(1)
        }
    }

    /// Edit the propagated weight in set 2, with and without visiting the calculator.
    func testEditPropagatedWeightKeepsFocus() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        let fields = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'"))
        fields.element(boundBy: 0).tap()
        fields.element(boundBy: 0).typeText("100")
        attachHierarchy(app, "after-set1")
        let set2 = fields.element(boundBy: 1)
        set2.tap()
        sleep(1)
        attachHierarchy(app, "after-tap-set2")
        set2.typeText("5")
        attachHierarchy(app, "after-type-set2")
        attachScreenshot(app, "after-type-set2")
    }

    /// A workout built in lbs, then the gym switched to kg before starting: the workout
    /// keeps lbs, so the cable calculator must show the kg stack converted to lbs.
    func testCableCalculatorInLbsWorkoutAtKgGym() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.tab("Workout")
        app.buttons["build_your_own_button"].tap()
        app.buttons["Add Exercise"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Cable Flyes")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cable Flyes'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.setGymUnitToKilograms()
        app.tab("Workout")
        app.buttons["Start Workout"].tap()
        app.openExercise("Cable Flyes")
        attachScreenshot(app, "cable-exercise")
        let weight = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: 0)
        weight.tap()
        weight.typeText("50")
        app.buttons.matching(identifier: "slider.horizontal.3").element(boundBy: 0).tap()
        sleep(1)
        attachScreenshot(app, "cable-calc")
        attachHierarchy(app, "cable-calc-tree")
    }

    /// Switch the gym to kg, then use the plate calculator in a kg workout.
    func testPlateCalculatorAfterSwitchingGymToKg() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.setGymUnitToKilograms()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        attachScreenshot(app, "kg-exercise")
        for (i, typed) in ["60", "61", "62.5"].enumerated() {
            let weight = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: i)
            weight.clearAndType(typed)
            app.buttons.matching(identifier: "circle.grid.2x2").element(boundBy: i).tap()
            sleep(1)
            attachScreenshot(app, "plate-calc-kg-\(typed)")
            app.buttons["Done"].firstMatch.tap()
            sleep(1)
        }
    }
}
