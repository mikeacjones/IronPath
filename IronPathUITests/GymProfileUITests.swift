import XCTest

final class GymProfileUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testExploreAddProfile() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.tab("Profile")
        app.buttons["Add Gym Profile"].tap()
        sleep(1)
        attachScreenshot(app, "add-profile")
        attachHierarchy(app, "add-profile-tree")
    }

    /// Launch with undecodable stored profiles (injected through the argument domain,
    /// which the app reads but never writes). The runner script then checks that the
    /// app did not write "gymProfiles" to its own defaults.
    func testLaunchWithUndecodableProfilesDoesNotWrite() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launchArguments += ["-gymProfiles", "<6e6f7065>"]
        app.launch()
        sleep(4)
        attachScreenshot(app, "launched-corrupt")
        app.terminate()
    }

    /// Launch with nothing stored; the app must not save profiles at launch.
    func testFreshLaunchDoesNotWriteProfiles() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        sleep(4)
        app.terminate()
    }

    /// Add a kg profile with an awkward name, switch to it, relaunch: the switch and the
    /// profile survive. Then try to delete profiles down to one.
    func testProfilesPersistAcrossRelaunchAndLastCannotBeDeleted() {
        let app = XCUIApplication.ironPath(locale: "en_US", language: "en")
        app.launch()
        app.completeOnboardingIfNeeded()
        app.tab("Profile")
        app.buttons["Add Gym Profile"].tap()
        let name = app.textFields["Profile Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Hotel 🏨 \"Gym\"")
        app.buttons["Kilograms (kg)"].tap()
        app.buttons["Save"].tap()
        sleep(1)
        let hotel = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hotel'")).firstMatch
        XCTAssertTrue(hotel.waitForExistence(timeout: 5))
        hotel.tap()
        sleep(1)
        attachScreenshot(app, "switched")
        attachHierarchy(app, "switched-tree")

        app.terminate()
        app.launch()
        app.tab("Profile")
        sleep(1)
        attachScreenshot(app, "after-relaunch")
        attachHierarchy(app, "after-relaunch-tree")
        let hotelAfter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hotel'")).firstMatch
        XCTAssertTrue(hotelAfter.waitForExistence(timeout: 5), "added profile should survive relaunch")
        XCTAssertTrue(hotelAfter.isSelected, "switched-to profile should still be active after relaunch")

        // Delete through the edit sheet until one profile is left; the last one must
        // not offer "Delete Profile".
        for _ in 0..<2 {
            let edit = app.buttons.matching(identifier: "pencil.circle").firstMatch
            guard edit.waitForExistence(timeout: 3) else { break }
            edit.tap()
            XCTAssertTrue(app.staticTexts["Edit Gym Profile"].waitForExistence(timeout: 3))
            for _ in 0..<4 { app.swipeUp() }
            let delete = app.buttons["Delete Profile"]
            if delete.waitForExistence(timeout: 3) {
                delete.tap()
                let confirm = app.alerts.buttons["Delete"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 3))
                confirm.tap()
                sleep(1)
            } else {
                attachScreenshot(app, "last-profile-edit")
                app.buttons["Cancel"].tap()
                sleep(1)
                break
            }
        }
        attachScreenshot(app, "after-deletes")
        let remaining = app.buttons.matching(NSPredicate(format: "label CONTAINS 'equipment types'")).count
        XCTAssertEqual(remaining, 1, "exactly one profile must remain")
    }
}
