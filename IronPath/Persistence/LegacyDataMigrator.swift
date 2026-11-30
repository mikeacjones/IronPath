import CloudKit
import Foundation
import OSLog
import Security

/// Imports data written by pre-SwiftData builds (UserDefaults JSON blobs, iCloud key-value
/// store, and the two single-record CloudKit blobs) into the document store.
///
/// Imports are unions by ID, so running against data that partially exists is safe. Legacy
/// values are left in place as a backup.
///
/// A new install can read the legacy data before sync has delivered the records that
/// replaced it. Every imported record is therefore stamped `legacyAge`, the oldest
/// possible modification date, so the synced record wins when it arrives. Deletions are
/// not remembered: a legacy value deleted after migration comes back on a new install.
@MainActor
enum LegacyDataMigrator {
    private static let localMigrationKey = "legacyMigration.local.v1"
    private static let cloudMigrationKey = "legacyMigration.cloudKit.v1"
    private static let cloudContainerID = "iCloud.com.kotrs.IronPath"

    enum LegacyKey {
        static let workoutHistory = "workout_history"
        static let userProfile = "user_profile"
        static let onboarding = "hasCompletedOnboarding"
        static let gymProfiles = "gymProfiles"
        static let activeGymProfileID = "activeGymProfileId"
        static let customExercises = "customExercises"
        static let customEquipment = "customEquipment"
        static let exercisePreferences = "exercise_preferences"

        static let cloudUserProfile = "cloud_user_profile"
        static let cloudOnboarding = "cloud_has_completed_onboarding"
        static let cloudActiveGymProfileID = "cloud_active_gym_profile_id"

        static let removedDefaults = [
            "anthropic_api_key", "openai_api_key", "ai_selected_provider", "ai_selected_model",
            "selected_claude_model", "api_debug_mode_enabled", "showAIWorkoutSummary",
            "workout_history_updated", "gym_settings_updated"
        ]
        static let removedCloudKeys = ["cloud_api_key", "openai_api_key"]
    }

    static let userProfileDocumentID = StableUUID.make(namespace: "singleton", key: "userProfile")

    /// Modification date given to imported legacy records; see the type comment.
    static let legacyAge = Date.distantPast

    /// Synchronous import of on-device legacy data. Must run before any store-backed manager is created.
    static func migrateLocalDataIfNeeded(
        store: DocumentStore,
        defaults: UserDefaults = AppEnvironment.defaults,
        legacyDefaults: UserDefaults = .standard,
        kvStore: NSUbiquitousKeyValueStore? = AppEnvironment.usesEphemeralStorage ? nil : .default
    ) {
        guard !defaults.bool(forKey: localMigrationKey) else { return }
        kvStore?.synchronize()

        let decoder = JSONDecoder()

        if let data = legacyDefaults.data(forKey: LegacyKey.workoutHistory) {
            importWorkouts(from: data, into: store, decoder: decoder)
        }

        if let data = legacyDefaults.data(forKey: LegacyKey.gymProfiles),
           let profiles = try? decoder.decode(LossyArray<GymProfile>.self, from: data) {
            let inserted = store.insertMissing(profiles.elements.map { ($0, $0.id, Date()) }, kind: .gymProfile, modifiedAt: legacyAge)
            AppLogger.persistence.info("Migrated \(inserted) gym profiles (\(profiles.failedCount) unreadable)")
        }

        if !store.contains(.userProfile, id: userProfileDocumentID) {
            let candidates = [kvStore?.data(forKey: LegacyKey.cloudUserProfile), legacyDefaults.data(forKey: LegacyKey.userProfile)]
            if let profile = candidates.compactMap({ $0 }).lazy.compactMap({ try? decoder.decode(UserProfile.self, from: $0) }).first {
                store.insertMissing(
                    [(profile, userProfileDocumentID, profile.createdAt)],
                    kind: .userProfile,
                    modifiedAt: legacyAge
                )
            }
        }

        if legacyDefaults.bool(forKey: LegacyKey.onboarding) || kvStore?.bool(forKey: LegacyKey.cloudOnboarding) == true {
            defaults.set(true, forKey: LegacyKey.onboarding)
        }

        if defaults.string(forKey: LegacyKey.activeGymProfileID) == nil {
            let legacyID = legacyDefaults.string(forKey: LegacyKey.activeGymProfileID)
                ?? kvStore?.string(forKey: LegacyKey.cloudActiveGymProfileID)
            if let legacyID {
                defaults.set(legacyID, forKey: LegacyKey.activeGymProfileID)
            }
        }

        if let data = legacyDefaults.data(forKey: LegacyKey.customExercises),
           let exercises = try? decoder.decode(LossyArray<Exercise>.self, from: data) {
            let items = exercises.elements.map { exercise -> (Exercise, UUID, Date) in
                var custom = exercise
                custom.isCustom = true
                return (custom, custom.id, Date())
            }
            store.insertMissing(items, kind: .customExercise, modifiedAt: legacyAge)
        }

        if let data = legacyDefaults.data(forKey: LegacyKey.customEquipment),
           let equipment = try? decoder.decode(LossyArray<CustomEquipment>.self, from: data) {
            store.insertMissing(equipment.elements.map { ($0, $0.id, $0.createdAt) }, kind: .customEquipment, modifiedAt: legacyAge)
        }

        let preferenceData = kvStore?.data(forKey: LegacyKey.exercisePreferences)
            ?? legacyDefaults.data(forKey: LegacyKey.exercisePreferences)
        if let preferenceData,
           let entries = try? decoder.decode(LossyArray<ExercisePreferenceEntry>.self, from: preferenceData) {
            let items = entries.elements
                .filter { $0.preference != .normal }
                .map { ($0, ExercisePreferenceManager.documentID(for: $0.exerciseName), $0.updatedAt) }
            store.insertMissing(items, kind: .exercisePreference, modifiedAt: legacyAge)
        }

        removeAIArtifacts(legacyDefaults: legacyDefaults, kvStore: kvStore)

        defaults.set(true, forKey: localMigrationKey)
    }

    /// Imports the legacy single-record CloudKit blobs. Runs in the background; retries on
    /// later launches until the records have been read (or confirmed absent).
    static func migrateCloudKitDataIfNeeded(store: DocumentStore, defaults: UserDefaults = AppEnvironment.defaults) async {
        guard !AppEnvironment.usesEphemeralStorage,
              !defaults.bool(forKey: cloudMigrationKey),
              FileManager.default.ubiquityIdentityToken != nil else { return }

        let database = CKContainer(identifier: cloudContainerID).privateCloudDatabase
        let decoder = JSONDecoder()

        do {
            var changed = false
            if let data = try await fetchLegacyBlob(named: "workout_history_v1", from: database) {
                changed = importWorkouts(from: data, into: store, decoder: decoder) > 0 || changed
            }
            if let data = try await fetchLegacyBlob(named: "gym_settings_v1", from: database),
               let profiles = try? decoder.decode(LossyArray<GymProfile>.self, from: data) {
                changed = store.insertMissing(profiles.elements.map { ($0, $0.id, Date()) }, kind: .gymProfile, modifiedAt: legacyAge) > 0 || changed
            }
            defaults.set(true, forKey: cloudMigrationKey)
            if changed {
                NotificationCenter.default.post(name: .documentStoreDidChange, object: nil)
            }
        } catch {
            AppLogger.persistence.error("Legacy CloudKit import failed, will retry: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    @discardableResult
    static func importWorkouts(from data: Data, into store: DocumentStore, decoder: JSONDecoder = JSONDecoder()) -> Int {
        guard let decoded = try? decoder.decode(LossyArray<Workout>.self, from: data) else {
            AppLogger.persistence.error("Legacy workout history could not be read")
            return 0
        }
        let workouts = decoded.elements.map(normalizeExerciseIDs)
        let inserted = store.insertMissing(workouts.map { ($0, $0.id, $0.historyDate) }, kind: .workout, modifiedAt: legacyAge)
        AppLogger.persistence.info("Migrated \(inserted) workouts (\(decoded.failedCount) unreadable)")
        return inserted
    }

    /// Built-in exercises used to get a fresh random ID every launch; give them their stable ID
    /// so history lookups and plans can match by ID as well as name.
    static func normalizeExerciseIDs(in workout: Workout) -> Workout {
        var copy = workout
        for index in copy.exercises.indices where !copy.exercises[index].exercise.isCustom {
            copy.exercises[index].exercise.id = Exercise.stableID(forName: copy.exercises[index].exercise.name)
        }
        return copy
    }

    private static func fetchLegacyBlob(named recordName: String, from database: CKDatabase) async throws -> Data? {
        do {
            let record = try await database.record(for: CKRecord.ID(recordName: recordName))
            return record["data"] as? Data
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            return nil
        }
    }

    private static func removeAIArtifacts(legacyDefaults: UserDefaults, kvStore: NSUbiquitousKeyValueStore?) {
        for key in LegacyKey.removedDefaults {
            legacyDefaults.removeObject(forKey: key)
        }
        for key in LegacyKey.removedCloudKeys {
            kvStore?.removeObject(forKey: key)
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.kotrs.IronPath.apiKeys"
        ]
        SecItemDelete(query as CFDictionary)
    }
}
