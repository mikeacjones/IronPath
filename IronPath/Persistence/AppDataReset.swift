import CloudKit
import Foundation
import OSLog

/// Erases all user data on this device and, through sync, on the user's other devices.
@MainActor
enum AppDataReset {
    static func clearAll(appState: AppState, store: DocumentStore? = nil, defaults: UserDefaults = AppEnvironment.defaults) async {
        let store = store ?? .shared
        ActiveWorkoutManager.shared.cancelWorkout()
        PendingWorkoutManager.shared.clearPendingWorkout()
        RestTimerManager.shared.stopTimer()

        for kind in DocumentKind.allCases {
            store.deleteAll(kind)
        }

        // Legacy blobs are removed too so the one-time migration can't bring data back.
        for key in [
            LegacyDataMigrator.LegacyKey.workoutHistory, LegacyDataMigrator.LegacyKey.userProfile,
            LegacyDataMigrator.LegacyKey.gymProfiles, LegacyDataMigrator.LegacyKey.customExercises,
            LegacyDataMigrator.LegacyKey.customEquipment, LegacyDataMigrator.LegacyKey.exercisePreferences,
            LegacyDataMigrator.LegacyKey.onboarding, LegacyDataMigrator.LegacyKey.activeGymProfileID
        ] {
            defaults.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        if !AppEnvironment.usesEphemeralStorage {
            let kvStore = NSUbiquitousKeyValueStore.default
            for key in [
                LegacyDataMigrator.LegacyKey.cloudUserProfile, LegacyDataMigrator.LegacyKey.cloudOnboarding,
                LegacyDataMigrator.LegacyKey.cloudActiveGymProfileID, LegacyDataMigrator.LegacyKey.exercisePreferences
            ] {
                kvStore.removeObject(forKey: key)
            }
            await deleteLegacyCloudRecords()
        }

        appState.resetOnboarding()
        GymProfileManager.shared.reload()
        WorkoutDataManager.shared.reload()
        CustomExerciseStore.shared.reload()
        CustomEquipmentStore.shared.reload()
        ExercisePreferenceManager.shared.reload()
        TrainingPlanManager.shared.reload()
    }

    private static func deleteLegacyCloudRecords() async {
        guard FileManager.default.ubiquityIdentityToken != nil else { return }
        let database = CKContainer(identifier: "iCloud.com.kotrs.IronPath").privateCloudDatabase
        for name in ["workout_history_v1", "gym_settings_v1"] {
            do {
                try await database.deleteRecord(withID: CKRecord.ID(recordName: name))
            } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
                continue
            } catch {
                AppLogger.persistence.error("Failed to delete legacy record \(name): \(error.localizedDescription)")
            }
        }
    }
}
