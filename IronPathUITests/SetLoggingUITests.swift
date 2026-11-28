import XCTest

/// Adversarial set-logging flows in a live workout.
final class SetLoggingUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func weightField(_ app: XCUIApplication, _ i: Int) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "placeholderValue == 'Weight'")).element(boundBy: i)
    }

    private func repsField(_ app: XCUIApplication, _ i: Int) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "placeholderValue == 'Reps'")).element(boundBy: i)
    }

    private func completeButton(_ app: XCUIApplication, _ i: Int) -> XCUIElement {
        app.buttons.matching(identifier: "complete_set_button").element(boundBy: i)
    }

    /// The "More" button inside the Log Sets sheet (the card behind it has one too).
    private func sheetMoreButton(_ app: XCUIApplication) -> XCUIElement {
        let candidates = app.buttons.matching(NSPredicate(format: "label == 'More'")).allElementsBoundByIndex
        return candidates.max { $0.frame.minY < $1.frame.minY } ?? app.buttons["More"]
    }

    /// Garbage reps fall back to the target; completing, un-completing and
    /// re-completing must leave a consistent set and a sane rest timer.
    func testCompleteUncompleteRecompleteAndGarbageReps() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")

        weightField(app, 0).tap()
        weightField(app, 0).typeText("100")
        repsField(app, 0).clearAndType("abc")
        completeButton(app, 0).tap()
        sleep(1)
        attachScreenshot(app, "after-complete-garbage-reps")
        attachHierarchy(app, "after-complete-tree")
        let reps = repsField(app, 0).value as? String ?? ""
        XCTAssertTrue(reps.allSatisfy(\.isNumber) && !reps.isEmpty, "reps should fall back to a number, got '\(reps)'")

        // Un-complete, then complete again, quickly.
        completeButton(app, 0).tap()
        completeButton(app, 0).tap()
        sleep(1)
        attachScreenshot(app, "after-recomplete")

        // Complete every set, including the last (no rest after the last set).
        completeButton(app, 1).tap()
        completeButton(app, 2).tap()
        sleep(1)
        attachScreenshot(app, "all-complete")
        attachHierarchy(app, "all-complete-tree")
        app.buttons["Done"].tap()
        sleep(1)
        attachScreenshot(app, "workout-after-sets")
        XCTAssertTrue(app.staticTexts["1/1"].exists, "progress should read 1/1")
        XCTAssertTrue(app.buttons["finish_workout_button"].label.contains("Complete"), "finish button should offer Complete Workout")
    }

    /// Explore the More menu for drop / rest-pause / warm-up sets.
    func testExploreAdvancedSets() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        sheetMoreButton(app).tap()
        sleep(1)
        attachScreenshot(app, "more")
        attachHierarchy(app, "more-tree")
    }

    /// Add a drop set and a rest-pause set, then poke them out of order.
    func testDropAndRestPauseSetsOutOfOrder() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.startCustomWorkout(with: "Barbell Bench Press, Barbell • Chest")
        app.openExercise("Barbell Bench Press")
        sheetMoreButton(app).tap()
        app.buttons["Drop Set, Reduce weight and continue without rest"].tap()
        sleep(1)
        attachScreenshot(app, "drop-added")
        sheetMoreButton(app).tap()
        app.buttons["Rest-Pause Set, Brief pauses to extend the set"].tap()
        sleep(1)
        for _ in 0..<2 { app.swipeUp() }
        attachScreenshot(app, "both-added")

        // 1. Tick the LAST drop first: the set is not complete, so no rest may start.
        partButton(app, "Drop 2").tap()
        sleep(1)
        attachScreenshot(app, "last-drop-first")
        XCTAssertFalse(app.staticTexts["Rest Time"].exists, "ticking the last drop alone must not start rest")
        XCTAssertTrue(app.staticTexts["1/3"].exists, "drop set should read 1/3")

        // 2. Finish the drop set: now rest starts.
        partButton(app, "Start").tap()
        partButton(app, "Drop 1").tap()
        sleep(1)
        attachScreenshot(app, "drop-complete")
        XCTAssertTrue(app.staticTexts["Rest Time"].waitForExistence(timeout: 3), "completing the drop set starts rest")

        // 3. Un-complete one drop: rest stops.
        partButton(app, "Drop 1").tap()
        sleep(1)
        attachScreenshot(app, "drop-uncompleted")
        XCTAssertFalse(app.staticTexts["Rest Time"].exists, "un-completing a set stops rest")

        // 4. Rest-pause: the initial mini-set starts the pause through the rest timer.
        partButton(app, "Initial").tap()
        sleep(1)
        attachScreenshot(app, "rest-pause-initial")
        attachHierarchy(app, "rest-pause-initial-tree")
        XCTAssertTrue(app.staticTexts["Rest Time"].waitForExistence(timeout: 3), "a non-final rest-pause part starts the pause")
        partButton(app, "Pause 1").tap()
        partButton(app, "Pause 2").tap()
        sleep(1)
        attachScreenshot(app, "rest-pause-complete")
        XCTAssertTrue(app.staticTexts["3/3"].exists, "rest-pause set should read 3/3")
        XCTAssertFalse(app.staticTexts["Rest Time"].exists, "the pause must stop once the last set is complete")
    }

    /// The tick button on the same row as a part label ("Drop 2", "Pause 1", ...).
    private func partButton(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let text = app.staticTexts[label].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 3), "no row \(label)")
        let midY = text.frame.midY
        let candidates = app.buttons.allElementsBoundByIndex.filter {
            ["circle", "checkmark.circle.fill", "checkmark.circle"].contains($0.identifier)
                && abs($0.frame.midY - midY) < 25
        }
        return candidates.first ?? app.buttons["missing-\(label)"]
    }

    /// Superset of bench + row: completing a working set moves to the other exercise.
    func testSupersetMovesBetweenExercises() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.tab("Workout")
        app.buttons["build_your_own_button"].tap()
        for (name, row) in [("Barbell Bench Press", "Barbell Bench Press, Barbell • Chest"), ("Barbell Row", "Barbell Row, Barbell • Back")] {
            app.buttons["Add Exercise"].firstMatch.tap()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap()
            search.typeText(name)
            let button = app.buttons[row]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            sleep(1)
        }
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Create Superset'")).firstMatch.tap()
        sleep(1)
        app.cells.containing(.staticText, identifier: "Barbell Bench Press").firstMatch.tap()
        app.cells.containing(.staticText, identifier: "Barbell Row").firstMatch.tap()
        app.buttons["Create"].tap()
        sleep(1)
        app.buttons["Start Workout"].tap()
        XCTAssertTrue(app.buttons["finish_workout_button"].waitForExistence(timeout: 5))
        attachScreenshot(app, "superset-active")
        app.openExercise("Barbell Bench Press")

        // Working set 1 of bench -> the sheet swaps to the row, no set rest in between.
        completeButton(app, 0).tap()
        sleep(2)
        attachScreenshot(app, "after-bench-set1")
        attachHierarchy(app, "after-bench-set1-tree")
        XCTAssertTrue(app.staticTexts["Exercise 2 of 2"].waitForExistence(timeout: 3), "superset should move to the row")

        // Row set 1 wraps around -> round rest, then back to bench.
        completeButton(app, 0).tap()
        sleep(2)
        attachScreenshot(app, "after-row-set1")
        attachHierarchy(app, "after-row-set1-tree")
        XCTAssertTrue(app.staticTexts["Exercise 1 of 2"].waitForExistence(timeout: 3), "superset should wrap to bench")

        // The "Next:" button (reported as not navigating).
        let nextButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Next: Barbell Row'")).firstMatch
        XCTAssertTrue(nextButton.waitForExistence(timeout: 3), "bench sheet should offer Next: Barbell Row")
        nextButton.tap()
        sleep(2)
        attachScreenshot(app, "after-next-button")
        XCTAssertTrue(app.staticTexts["Exercise 2 of 2"].waitForExistence(timeout: 3), "Next should swap to the row, not dismiss")
    }
}
