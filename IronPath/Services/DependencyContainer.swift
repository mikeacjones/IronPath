import Foundation
import SwiftUI

// MARK: - Dependency Container

/// Central dependency injection container for the application
/// Provides factory methods for ViewModels with all dependencies injected
/// Enables easy testing by allowing mock implementations to be injected
@Observable
@MainActor
final class DependencyContainer {
    static let shared = DependencyContainer()

    // MARK: - Dependencies

    /// The lifter's saved workouts and what is derived from them
    let workoutHistory: WorkoutHistory

    /// Active workout session management
    let activeWorkoutManager: ActiveWorkoutManaging

    /// Pending workout storage
    let pendingWorkoutManager: PendingWorkoutManaging

    /// Rest timer management
    let restTimerManager: RestTimerManaging

    /// Exercise timer management (for timed exercises like planks)
    let exerciseTimerManager: ExerciseTimerManaging

    /// The lifter's Gym Profiles and the active one
    let gymProfiles: GymProfiles

    /// AI provider management
    let aiProviderManager: AIProviderManaging

    /// Workout generation with the lifter's AI model
    let workoutAI: WorkoutAI

    /// Exercise similarity calculations
    let similarityService: ExerciseSimilarityServicing

    /// Exercise preference management
    let exercisePreferenceManager: ExercisePreferenceManaging

    /// App settings
    let appSettings: AppSettingsProviding

    /// Equipment manager
    let equipmentManager: EquipmentManaging

    /// Custom equipment storage
    let customEquipmentStore: CustomEquipmentStoring

    /// Custom exercise storage
    let customExerciseStore: CustomExerciseStoring

    /// Exercise database
    let exerciseDatabase: ExerciseDatabaseProviding

    /// Exercise matcher for import
    let exerciseMatcher: ExerciseMatching

    /// Import manager for workout imports
    let importManager: ImportManaging

    // MARK: - Initialization

    /// Create container with production dependencies (default)
    init() {
        let gymProfiles = GymProfiles(storage: CloudSyncManager.shared)
        let workoutHistory = WorkoutHistory(storage: CloudSyncManager.shared)
        self.gymProfiles = gymProfiles
        self.workoutHistory = workoutHistory
        self.activeWorkoutManager = ActiveWorkoutManager.shared
        self.pendingWorkoutManager = PendingWorkoutManager.shared
        self.restTimerManager = RestTimerManager.shared
        self.exerciseTimerManager = ExerciseTimerManager.shared
        self.aiProviderManager = AIProviderManager.shared
        self.workoutAI = WorkoutAI(environment: .live(gym: { gymProfiles.active }, history: workoutHistory))
        self.similarityService = ExerciseSimilarityService.shared
        self.exercisePreferenceManager = ExercisePreferenceManager.shared
        self.appSettings = AppSettings.shared
        self.equipmentManager = EquipmentManager.shared
        self.customEquipmentStore = CustomEquipmentStore.shared
        self.customExerciseStore = CustomExerciseStore.shared
        self.exerciseDatabase = ExerciseDatabase.shared
        self.exerciseMatcher = ExerciseMatcher()
        self.importManager = ImportManager(history: workoutHistory)
    }

    /// Create container with custom dependencies (for testing)
    init(
        workoutHistory: WorkoutHistory,
        activeWorkoutManager: ActiveWorkoutManaging,
        pendingWorkoutManager: PendingWorkoutManaging,
        restTimerManager: RestTimerManaging,
        exerciseTimerManager: ExerciseTimerManaging,
        gymProfiles: GymProfiles,
        aiProviderManager: AIProviderManaging,
        similarityService: ExerciseSimilarityServicing,
        exercisePreferenceManager: ExercisePreferenceManaging,
        appSettings: AppSettingsProviding,
        equipmentManager: EquipmentManaging,
        customEquipmentStore: CustomEquipmentStoring,
        customExerciseStore: CustomExerciseStoring,
        exerciseDatabase: ExerciseDatabaseProviding,
        exerciseMatcher: ExerciseMatching,
        importManager: ImportManaging,
        workoutAI: WorkoutAI? = nil
    ) {
        self.workoutHistory = workoutHistory
        self.activeWorkoutManager = activeWorkoutManager
        self.pendingWorkoutManager = pendingWorkoutManager
        self.restTimerManager = restTimerManager
        self.exerciseTimerManager = exerciseTimerManager
        self.gymProfiles = gymProfiles
        self.aiProviderManager = aiProviderManager
        self.workoutAI = workoutAI ?? WorkoutAI(environment: .live(gym: { gymProfiles.active }, history: workoutHistory))
        self.similarityService = similarityService
        self.exercisePreferenceManager = exercisePreferenceManager
        self.appSettings = appSettings
        self.equipmentManager = equipmentManager
        self.customEquipmentStore = customEquipmentStore
        self.customExerciseStore = customExerciseStore
        self.exerciseDatabase = exerciseDatabase
        self.exerciseMatcher = exerciseMatcher
        self.importManager = importManager
    }

    // MARK: - ViewModel Factory Methods

    /// Create an ActiveWorkoutViewModel with all dependencies
    func makeActiveWorkoutViewModel(
        workout: Workout,
        userProfile: UserProfile?
    ) -> ActiveWorkoutViewModel {
        ActiveWorkoutViewModel(
            workout: workout,
            userProfile: userProfile,
            activeWorkoutManager: activeWorkoutManager,
            history: workoutHistory,
            restTimerManager: restTimerManager
        )
    }

    /// Create a WorkoutEditorViewModel
    func makeWorkoutEditorViewModel(
        workout: Workout,
        userProfile: UserProfile? = nil
    ) -> WorkoutEditorViewModel {
        WorkoutEditorViewModel(
            workout: workout,
            userProfile: userProfile
        )
    }

    /// Create an ExerciseReplacementViewModel with all dependencies
    func makeExerciseReplacementViewModel() -> ExerciseReplacementViewModel {
        ExerciseReplacementViewModel(
            workoutAI: workoutAI,
            similarityService: similarityService,
            gymProfiles: gymProfiles
        )
    }
}

// MARK: - Environment Key

/// Environment key for accessing the dependency container
private struct DependencyContainerKey: EnvironmentKey {
    static let defaultValue = DependencyContainer.shared
}

extension EnvironmentValues {
    var dependencyContainer: DependencyContainer {
        get { self[DependencyContainerKey.self] }
        set { self[DependencyContainerKey.self] = newValue }
    }
}

extension View {
    /// Inject a custom dependency container into the view hierarchy
    func dependencyContainer(_ container: DependencyContainer) -> some View {
        environment(\.dependencyContainer, container)
    }
}
