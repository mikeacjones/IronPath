import XCTest

/// Walks the app screen by screen and attaches a screenshot of each, so the
/// Liquid Glass surfaces can be reviewed visually. Also asserts that the
/// controls on the floating bars stay hittable while content scrolls under them.
final class GlassTourUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    /// Onboarding step by step, with a screenshot of each page.
    func testTourOnboarding() {
        XCUIDevice.shared.appearance = .light
        let app = XCUIApplication.ironPath(seeded: false)
        app.launch()
        app.dismissNotificationPromptIfShown(timeout: 4)
        let next = app.buttons["Next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        attachScreenshot(app, "onboarding-0-welcome")
        next.tap()
        let nameField = app.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap()
        nameField.typeText("Tester")
        attachScreenshot(app, "onboarding-1-name")
        for step in 2...8 {
            XCTAssertTrue(next.isHittable || app.buttons["Get Started"].isHittable, "step \(step - 1): Next must be hittable")
            if next.exists { next.tap() }
            sleep(1)
            if step == 3 {
                let goal = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Muscle' OR label CONTAINS[c] 'Strength'")).firstMatch
                if goal.waitForExistence(timeout: 2) { goal.tap() }
            }
            if step == 6 {
                let gym = app.textFields.firstMatch
                if gym.exists, (gym.value as? String ?? "").isEmpty || gym.value as? String == gym.placeholderValue {
                    gym.tap(); gym.typeText("Home")
                }
            }
            if step == 7 {
                for equipment in ["Barbell", "Dumbbells", "Cable"] {
                    let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", equipment)).firstMatch
                    if card.waitForExistence(timeout: 2) { card.tap() }
                }
            }
            attachScreenshot(app, "onboarding-\(step)")
        }
        attachHierarchy(app, "onboarding-last-tree")
        let start = app.buttons["Get Started"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        XCTAssertTrue(start.isHittable)
        start.tap()
        XCTAssertTrue(app.tabBars.buttons["Workout"].waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot(app, "home-after-onboarding")

        // Onboarding ends with a plan already built from the answers.
        XCTAssertTrue(app.buttons["start_plan_session_button"].waitForExistence(timeout: 5))
    }

    /// Settings, editors, calculators, the exercise picker and the completion summary.
    func testTourSecondaryScreens() {
        XCUIDevice.shared.appearance = .light
        let app = XCUIApplication.ironPath(seeded: true, history: true)
        app.launch()
        app.dismissNotificationPromptIfShown()
        XCTAssertTrue(app.tabBars.buttons["Workout"].waitForExistence(timeout: 10))

        func shot(_ name: String) { sleep(1); attachScreenshot(app, "sec-\(name)") }
        @discardableResult func tapIfExists(_ element: XCUIElement, _ timeout: TimeInterval = 2) -> Bool {
            guard element.waitForExistence(timeout: timeout) else { return false }
            if !element.isHittable { app.swipeUp() }
            guard element.isHittable else { return false }
            element.tap()
            return true
        }
        func dismissSheet() {
            for label in ["Cancel", "Done", "Close"] {
                let b = app.buttons[label].firstMatch
                if b.exists && b.isHittable { b.tap(); sleep(1); return }
            }
            app.swipeDown(velocity: .fast)
            sleep(1)
        }

        // Profile: equipment settings and its editors.
        app.tab("Profile")
        if tapIfExists(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Equipment Settings'")).firstMatch) {
            shot("equipment-settings")
            attachHierarchy(app, "sec-equipment-settings-tree")
            if tapIfExists(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Cable Machines'")).firstMatch) {
                shot("cable-machines")
                if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap() }
                sleep(1)
            }
            if tapIfExists(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dumbbells'")).firstMatch) {
                shot("dumbbells")
                dismissSheet()
            }
            dismissSheet()
        }
        if tapIfExists(app.buttons["Add Gym Profile"]) {
            shot("gym-profile-editor")
            app.swipeUp()
            shot("gym-profile-editor-scrolled")
            dismissSheet()
        }
        app.swipeUp(); app.swipeUp(); app.swipeUp()
        shot("profile-bottom")
        attachHierarchy(app, "sec-profile-bottom-tree")
        if tapIfExists(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Equipment Manager'")).firstMatch) {
            shot("equipment-manager")
            attachHierarchy(app, "sec-equipment-manager-tree")
            app.navigationBars.buttons.firstMatch.tap()
            sleep(1)
        }
        if tapIfExists(app.buttons["Edit Profile"]) {
            shot("edit-profile")
            dismissSheet()
        }

        // History: manual entry and the import wizard.
        app.tab("History")
        if tapIfExists(app.buttons["add_workout_menu"]) {
            shot("history-add-menu")
            if tapIfExists(app.buttons["Add Workout"]) {
                shot("add-historical-workout")
                dismissSheet()
            }
        }
        if tapIfExists(app.buttons["add_workout_menu"]) {
            if tapIfExists(app.buttons["Import from FitBod"]) {
                shot("import-wizard")
                dismissSheet()
            }
        }

        // Build Your Own: exercise picker, plate calculator, completion summary.
        app.tab("Workout")
        XCTAssertTrue(app.buttons["build_your_own_button"].waitForExistence(timeout: 5))
        app.buttons["build_your_own_button"].tap()
        shot("pending-empty")
        app.buttons["Add Exercise"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        shot("add-exercise")
        search.tap()
        search.typeText("Barbell Bench")
        shot("add-exercise-search")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Barbell Bench Press'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let start = app.buttons["Start Workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        shot("pending-one-exercise")
        start.tap()
        XCTAssertTrue(app.buttons["finish_workout_button"].waitForExistence(timeout: 5))
        app.openExercise("Barbell Bench Press")
        XCTAssertTrue(app.completeSetButtons.firstMatch.waitForExistence(timeout: 5))
        let weight = app.weightFields.element(boundBy: 0)
        weight.tap()
        weight.typeText("135")
        shot("log-sets-keyboard")
        let calculator = app.buttons.matching(identifier: "circle.grid.2x2").firstMatch
        XCTAssertTrue(calculator.waitForExistence(timeout: 3), "barbell sets should offer the plate calculator")
        calculator.tap()
        XCTAssertTrue(app.staticTexts["Plate Calculator"].waitForExistence(timeout: 3))
        shot("plate-calculator")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Plate Calculator"].waitForNonExistence(timeout: 3))
        // Scrolling the sheet puts the number pad away.
        app.swipeUp()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "scrolling Log Sets should dismiss the keyboard")
        shot("log-sets-keyboard-dismissed")
        if tapIfExists(app.buttons["More"].firstMatch) {
            shot("more-menu")
            attachHierarchy(app, "sec-more-menu-tree")
            let drop = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Drop Set'")).firstMatch
            if drop.waitForExistence(timeout: 2) { drop.tap(); shot("drop-set-added") } else { app.tap() }
        }
        let count = app.completeSetButtons.count
        for i in 0..<count {
            let b = app.completeSetButtons.element(boundBy: i)
            if b.exists && b.isHittable { b.tap() }
        }
        shot("all-sets-complete")
        app.buttons["Done"].firstMatch.tap()
        shot("active-after-logging")
        XCTAssertTrue(app.staticTexts["1/1"].waitForExistence(timeout: 3), "progress should read 1/1 after logging every set")
        let finish = app.buttons["finish_workout_button"]
        XCTAssertTrue(finish.label.contains("Complete"), "finish button should offer Complete Workout, got \(finish.label)")
        finish.tap()
        sleep(2)
        shot("completion-summary")
        attachHierarchy(app, "sec-completion-tree")
        app.swipeUp()
        shot("completion-summary-scrolled")
    }

    func testTourLight() { tour(dark: false) }
    func testTourDark() { tour(dark: true) }

    private func tour(dark: Bool) {
        let p = dark ? "dark" : "light"
        XCUIDevice.shared.appearance = dark ? .dark : .light
        let app = XCUIApplication.ironPath(seeded: true, history: true)
        app.launch()
        app.dismissNotificationPromptIfShown()
        XCTAssertTrue(app.tabBars.buttons["Workout"].waitForExistence(timeout: 10))

        // Tabs
        for tab in ["Workout", "History", "Progress", "Profile"] {
            app.tab(tab)
            sleep(1)
            attachScreenshot(app, "\(p)-tab-\(tab)")
            app.swipeUp()
            attachScreenshot(app, "\(p)-tab-\(tab)-scrolled")
        }

        // History detail
        app.tab("History")
        app.swipeDown(); app.swipeDown()
        let historyRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout_history_row_'")).firstMatch
        if historyRow.waitForExistence(timeout: 3) {
            if !historyRow.isHittable { app.swipeUp() }
            historyRow.tap()
            sleep(1)
            attachScreenshot(app, "\(p)-history-detail")
            app.swipeUp()
            attachScreenshot(app, "\(p)-history-detail-scrolled")
            app.navigationBars.buttons.firstMatch.tap()
        }

        // Plan overview
        app.tab("Workout")
        let plan = app.buttons["view_plan_button"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.tap()
        sleep(1)
        attachScreenshot(app, "\(p)-plan")
        app.swipeUp()
        attachScreenshot(app, "\(p)-plan-scrolled")
        app.navigationBars.buttons.firstMatch.tap()

        // Quick workout sheet
        let quick = app.buttons["quick_workout_button"]
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        sleep(1)
        attachScreenshot(app, "\(p)-quick-workout")
        app.buttons["Cancel"].firstMatch.tap()

        // Today's session: pending workout with a floating Start bar.
        let startSession = app.buttons["start_plan_session_button"]
        XCTAssertTrue(startSession.waitForExistence(timeout: 5))
        startSession.tap()
        let start = app.buttons["Start Workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        attachScreenshot(app, "\(p)-pending-workout")
        attachHierarchy(app, "\(p)-pending-tree")
        app.swipeUp()
        attachScreenshot(app, "\(p)-pending-workout-scrolled")
        XCTAssertTrue(start.isHittable, "Start Workout must stay reachable on the floating bar")
        start.tap()

        // Live workout
        let finish = app.buttons["finish_workout_button"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        attachScreenshot(app, "\(p)-active")
        app.swipeUp()
        attachScreenshot(app, "\(p)-active-scrolled")
        XCTAssertTrue(finish.isHittable, "Finish must stay reachable on the floating bar")
        app.swipeDown(); app.swipeDown()

        // Log a set: rest timer bar appears.
        let firstCard = app.buttons.matching(NSPredicate(format: "label CONTAINS 'sets'")).firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 5))
        firstCard.tap()
        XCTAssertTrue(app.completeSetButtons.firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, "\(p)-log-sets")
        attachHierarchy(app, "\(p)-log-sets-tree")
        app.completeSetButtons.element(boundBy: 0).tap()
        sleep(1)
        attachScreenshot(app, "\(p)-log-sets-resting")
        app.swipeUp()
        attachScreenshot(app, "\(p)-log-sets-scrolled")
        app.buttons["Done"].firstMatch.tap()
        sleep(1)
        attachScreenshot(app, "\(p)-active-resting")
        let plus = app.buttons["+30s"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 3), "rest timer bar should show after logging a set")
        XCTAssertTrue(plus.isHittable, "rest timer controls must be hittable")
        plus.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+/[0-9]+'")).firstMatch.exists,
                      "progress header should still be visible")

        // Finish early and see the summary.
        finish.tap()
        sleep(2)
        attachScreenshot(app, "\(p)-finish-1")
        attachHierarchy(app, "\(p)-finish-tree")
    }

    /// Equipment editors, the cable calculator and the custom exercise form.
    func testTourEquipmentScreens() {
        XCUIDevice.shared.appearance = .light
        let app = XCUIApplication.ironPath(seeded: true, history: false)
        app.launch()
        app.dismissNotificationPromptIfShown()
        XCTAssertTrue(app.tabBars.buttons["Workout"].waitForExistence(timeout: 10))
        func shot(_ name: String) { sleep(1); attachScreenshot(app, "eq-\(name)") }
        func label(_ text: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }

        app.tab("Profile")
        XCTAssertTrue(label("Equipment Settings").waitForExistence(timeout: 5))
        label("Equipment Settings").tap()
        XCTAssertTrue(label("Default Cable Machine").waitForExistence(timeout: 5))
        label("Default Cable Machine").tap()
        shot("cable-machine-editor")
        attachHierarchy(app, "eq-cable-editor-tree")
        app.swipeUp()
        shot("cable-machine-editor-scrolled")
        for name in ["Cancel", "Done", "Save"] where app.buttons[name].firstMatch.exists {
            app.buttons[name].firstMatch.tap(); break
        }
        sleep(1)
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap() }
        sleep(1)

        // Edit the active gym profile.
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        shot("gym-profile-edit")
        app.swipeUp(); app.swipeUp()
        shot("gym-profile-edit-bottom")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)

        // Further down the Profile tab.
        app.swipeUp()
        shot("profile-middle")
        attachHierarchy(app, "eq-profile-middle-tree")
        if label("Equipment Manager").exists, label("Equipment Manager").isHittable {
            label("Equipment Manager").tap()
            shot("equipment-manager")
            attachHierarchy(app, "eq-equipment-manager-tree")
            app.navigationBars.buttons.firstMatch.tap()
            sleep(1)
        }
        if app.buttons["Edit Profile"].exists, app.buttons["Edit Profile"].isHittable {
            app.buttons["Edit Profile"].tap()
            shot("edit-profile")
            app.buttons["Cancel"].firstMatch.tap()
            sleep(1)
        }

        // Custom exercise form and the cable calculator.
        app.tab("Workout")
        app.buttons["build_your_own_button"].tap()
        app.buttons["Add Exercise"].firstMatch.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
        if app.buttons["Custom"].firstMatch.exists {
            app.buttons["Custom"].firstMatch.tap()
            shot("custom-exercises")
            attachHierarchy(app, "eq-custom-tree")
            app.buttons["Library"].firstMatch.tap()
        }
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Cable Flyes")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cable Fl'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["Start Workout"].tap()
        XCTAssertTrue(app.buttons["finish_workout_button"].waitForExistence(timeout: 5))
        app.openExercise("Cable Fl")
        XCTAssertTrue(app.completeSetButtons.firstMatch.waitForExistence(timeout: 5))
        let weight = app.weightFields.element(boundBy: 0)
        weight.tap()
        weight.typeText("50")
        let calculator = app.buttons.matching(identifier: "slider.horizontal.3").firstMatch
        XCTAssertTrue(calculator.waitForExistence(timeout: 3), "cable sets should offer the cable calculator")
        calculator.tap()
        shot("cable-calculator")
        app.swipeUp()
        shot("cable-calculator-scrolled")
    }
}
