import XCTest
import SwiftData
@testable import IronPath

@MainActor
final class StoreBackedManagerTests: XCTestCase {

    // MARK: - Gym profiles

    func testGymProfileManagerCreatesSingleDefault() {
        let store = TestStores.makeStore()
        let defaults = TestStores.makeDefaults()

        let first = GymProfileManager(store: store, defaults: defaults)
        let second = GymProfileManager(store: store, defaults: defaults)

        XCTAssertEqual(first.profiles.count, 1)
        XCTAssertEqual(second.profiles.map(\.id), first.profiles.map(\.id))
    }

    func testAutoCreatedPlaceholderIsDroppedWhenSyncedProfilesArrive() {
        let store = TestStores.makeStore()
        let defaults = TestStores.makeDefaults()
        let manager = GymProfileManager(store: store, defaults: defaults)
        let placeholder = manager.profiles[0].id

        var synced = GymProfile.defaultProfile
        synced.name = "Synced Gym"
        store.upsert(synced, kind: .gymProfile, id: synced.id)
        manager.reload()

        XCTAssertEqual(manager.profiles.map(\.name), ["Synced Gym"])
        XCTAssertFalse(store.contains(.gymProfile, id: placeholder))
    }

    func testUnreadableProfilesAreNotOverwritten() throws {
        let store = TestStores.makeStore()
        let id = UUID()
        store.container.mainContext.insert(StoredDocument(documentID: id, kind: .gymProfile, payload: Data("[]".utf8), sortDate: .now))
        try store.container.mainContext.save()

        let manager = GymProfileManager(store: store, defaults: TestStores.makeDefaults())

        XCTAssertEqual(manager.profiles.count, 1)
        XCTAssertEqual(store.count(.gymProfile), 1)
        XCTAssertTrue(store.contains(.gymProfile, id: id))
    }

    func testCoalescedEditsPersistOnFlush() {
        let store = TestStores.makeStore()
        let defaults = TestStores.makeDefaults()
        let manager = GymProfileManager(store: store, defaults: defaults)

        manager.updateActiveProfile { $0.name = "Garage" }
        manager.flushPendingSaves()

        XCTAssertEqual(GymProfileManager(store: store, defaults: defaults).activeProfile?.name, "Garage")
    }

    func testActiveProfileSurvivesRelaunch() {
        let store = TestStores.makeStore()
        let defaults = TestStores.makeDefaults()
        let manager = GymProfileManager(store: store, defaults: defaults)
        var second = GymProfile.defaultProfile
        second.name = "Zeta Gym"
        manager.addProfile(second)
        manager.switchToProfile(second)

        XCTAssertEqual(GymProfileManager(store: store, defaults: defaults).activeProfile?.id, second.id)
    }

    func testGymSettingsWritesThroughToActiveProfile() {
        let store = TestStores.makeStore()
        let defaults = TestStores.makeDefaults()
        let manager = GymProfileManager(store: store, defaults: defaults)
        let settings = GymSettings(profileManager: manager)

        settings.selectedBarWeight = 35
        manager.flushPendingSaves()

        XCTAssertEqual(GymProfileManager(store: store, defaults: defaults).activeProfile?.selectedBarWeight, 35)
    }

    /// Plans round through GymSettings. A gym with only 45s and 35s can load 2 x 35 a side
    /// (185 on a 45 bar), which a heaviest-first fill misses, and cannot load more plates
    /// than it owns.
    func testGymSettingsRoundsToWhatThePlatesCanMake() {
        let manager = GymProfileManager(store: TestStores.makeStore(), defaults: TestStores.makeDefaults())
        let settings = GymSettings(profileManager: manager)
        settings.selectedBarWeight = 45
        settings.defaultAvailablePlates = [AvailablePlate(weight: 45, count: 1), AvailablePlate(weight: 35, count: 2)]

        let valid = settings.validWeights(for: .barbell, exerciseName: nil)
        XCTAssertEqual(valid, [45, 115, 135, 185, 205, 275])
        XCTAssertEqual(settings.roundToValidWeight(180, for: .barbell, exerciseName: nil), 185)
        XCTAssertEqual(settings.nextWeightUp(from: 205, for: .barbell, exerciseName: nil), 275)
        XCTAssertEqual(settings.nextWeightUp(from: 275, for: .barbell, exerciseName: nil), 275)
        XCTAssertEqual(settings.weightAtOrBelow(200, for: .barbell, exerciseName: nil), 185)
        XCTAssertEqual(settings.weightAtOrBelow(10, for: .barbell, exerciseName: nil), 45)
    }

    func testGymSettingsLeavesUnlistedEquipmentUnrounded() {
        let manager = GymProfileManager(store: TestStores.makeStore(), defaults: TestStores.makeDefaults())
        let settings = GymSettings(profileManager: manager)

        XCTAssertEqual(settings.validWeights(for: .resistanceBands, exerciseName: nil), [])
        XCTAssertEqual(settings.roundToValidWeight(37, for: .resistanceBands, exerciseName: nil), 37)
        XCTAssertEqual(settings.weightAtOrBelow(37, for: .bodyweightOnly, exerciseName: nil), 37)
    }

    // MARK: - Custom exercises and preferences

    func testCustomExerciseDuplicateNamesAreRejected() throws {
        let store = TestStores.makeStore()
        let customs = CustomExerciseStore(store: store)
        var exercise = TestData.dumbbellCurl
        exercise.name = "Garage Rig Curl"

        try customs.addExercise(exercise)
        var duplicate = exercise
        duplicate.id = UUID()
        duplicate.name = "garage rig curl"

        XCTAssertThrowsError(try customs.addExercise(duplicate))
        XCTAssertEqual(CustomExerciseStore(store: store).exercises.count, 1)
    }

    func testPreferencesPersistOnePerExercise() {
        let store = TestStores.makeStore()
        let preferences = ExercisePreferenceManager(store: store)

        preferences.setPreference(.preferMore, for: "Lat Pulldown")
        preferences.setPreference(.doNotSuggest, for: "lat pulldown")
        preferences.setPreference(.normal, for: "Bench Press")

        let reloaded = ExercisePreferenceManager(store: store)
        XCTAssertEqual(reloaded.getPreference(for: "Lat Pulldown"), .doNotSuggest)
        XCTAssertEqual(store.count(.exercisePreference), 1)
    }

    // MARK: - App state

    func testOnboardingAndProfileRoundTrip() {
        let store = TestStores.makeStore()
        let defaults = TestStores.makeDefaults()
        let state = AppState(store: store, defaults: defaults)
        XCTAssertFalse(state.isOnboarded)

        state.completeOnboarding(profile: TestData.sampleUserProfile)
        XCTAssertTrue(AppState(store: store, defaults: defaults).isOnboarded)
        XCTAssertEqual(AppState(store: store, defaults: defaults).userProfile?.name, "Test User")

        state.resetOnboarding()
        let reset = AppState(store: store, defaults: defaults)
        XCTAssertFalse(reset.isOnboarded)
        XCTAssertNil(reset.userProfile)
    }
}
