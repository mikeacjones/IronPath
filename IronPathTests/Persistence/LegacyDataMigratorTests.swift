import XCTest
@testable import IronPath

@MainActor
final class LegacyDataMigratorTests: XCTestCase {
    private var store: DocumentStore!
    private var defaults: UserDefaults!
    private var legacy: UserDefaults!

    override func setUp() async throws {
        store = TestStores.makeStore()
        defaults = TestStores.makeDefaults()
        legacy = TestStores.makeDefaults()
    }

    private func migrate() {
        LegacyDataMigrator.migrateLocalDataIfNeeded(store: store, defaults: defaults, legacyDefaults: legacy, kvStore: nil)
    }

    func testImportsAllLegacyBlobs() throws {
        let encoder = JSONEncoder()
        let workouts = (0..<120).map { TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: Double($0)) }
        legacy.set(try encoder.encode(workouts), forKey: LegacyDataMigrator.LegacyKey.workoutHistory)

        var gym = GymProfile.defaultProfile
        gym.name = "Home"
        legacy.set(try encoder.encode([gym]), forKey: LegacyDataMigrator.LegacyKey.gymProfiles)
        legacy.set(gym.id.uuidString, forKey: LegacyDataMigrator.LegacyKey.activeGymProfileID)

        legacy.set(try encoder.encode(TestData.sampleUserProfile), forKey: LegacyDataMigrator.LegacyKey.userProfile)
        legacy.set(true, forKey: LegacyDataMigrator.LegacyKey.onboarding)

        var custom = TestData.dumbbellCurl
        custom.name = "Spider Curl"
        legacy.set(try encoder.encode([custom]), forKey: LegacyDataMigrator.LegacyKey.customExercises)

        let preference = ExercisePreferenceEntry(exerciseName: "Barbell Squat", preference: .doNotSuggest)
        legacy.set(try encoder.encode([preference]), forKey: LegacyDataMigrator.LegacyKey.exercisePreferences)

        migrate()

        XCTAssertEqual(store.count(.workout), 120)
        XCTAssertEqual(store.values(.gymProfile, as: GymProfile.self).map(\.name), ["Home"])
        XCTAssertEqual(defaults.string(forKey: LegacyDataMigrator.LegacyKey.activeGymProfileID), gym.id.uuidString)
        XCTAssertEqual(store.value(.userProfile, id: LegacyDataMigrator.userProfileDocumentID, as: UserProfile.self)?.name, "Test User")
        XCTAssertTrue(defaults.bool(forKey: LegacyDataMigrator.LegacyKey.onboarding))
        XCTAssertEqual(store.values(.customExercise, as: Exercise.self).first?.isCustom, true)
        XCTAssertTrue(ExercisePreferenceManager(store: store).isExerciseBlocked("barbell squat"))
    }

    func testRunsOnlyOnce() throws {
        let workout = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 1)
        legacy.set(try JSONEncoder().encode([workout]), forKey: LegacyDataMigrator.LegacyKey.workoutHistory)
        migrate()
        store.deleteAll(.workout)

        migrate()

        XCTAssertEqual(store.count(.workout), 0, "A second launch must not re-import deleted workouts")
    }

    func testCorruptEntriesDoNotBlockOthers() throws {
        let good = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 1)
        let goodJSON = String(data: try JSONEncoder().encode(good), encoding: .utf8)!
        legacy.set(Data("[\(goodJSON), {\"broken\": true}]".utf8), forKey: LegacyDataMigrator.LegacyKey.workoutHistory)

        migrate()

        XCTAssertEqual(store.count(.workout), 1)
    }

    func testBuiltInExerciseIDsAreNormalized() throws {
        let builtIn = try XCTUnwrap(ExerciseDatabase.shared.exercises.first)
        var stale = builtIn
        stale.id = UUID()
        let workout = Workout(name: "Old", exercises: [WorkoutExercise(exercise: stale, orderIndex: 0)], completedAt: Date())
        legacy.set(try JSONEncoder().encode([workout]), forKey: LegacyDataMigrator.LegacyKey.workoutHistory)

        migrate()

        let migrated = try XCTUnwrap(store.values(.workout, as: Workout.self).first)
        XCTAssertEqual(migrated.exercises.first?.exercise.id, Exercise.stableID(forName: builtIn.name))
    }

    func testRemovesAIKeys() {
        legacy.set("sk-test", forKey: "anthropic_api_key")
        legacy.set("claude", forKey: "ai_selected_provider")

        migrate()

        XCTAssertNil(legacy.string(forKey: "anthropic_api_key"))
        XCTAssertNil(legacy.string(forKey: "ai_selected_provider"))
    }
}
