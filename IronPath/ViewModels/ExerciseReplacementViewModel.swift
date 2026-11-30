import Foundation
import SwiftUI

// MARK: - Exercise Replacement ViewModel

/// Exercise swaps ranked by similarity (muscles, movement pattern, equipment), limited to
/// equipment in the active gym and excluding blocked exercises.
@Observable
@MainActor
final class ExerciseReplacementViewModel {

    // MARK: - State

    /// The exercise being replaced
    var exerciseToReplace: WorkoutExercise?

    /// Free-text filter over all candidate exercises
    var searchText: String = ""

    private(set) var similaritySuggestions: [(Exercise, Double)] = []

    // MARK: - Dependencies

    private let similarityService: ExerciseSimilarityServicing
    private let gymProfileManager: GymProfileManaging
    private let preferenceProvider: @MainActor (String) -> ExerciseSuggestionPreference
    private let loadSuggestion: @MainActor (Exercise) -> LoadPrescription?
    private let exerciseCountProvider: @MainActor () -> Int
    private var userProfile: UserProfile?

    // MARK: - Context

    /// Current workout exercises (for excluding from suggestions)
    var currentWorkoutExercises: [String] = []

    var currentWorkout: Workout?

    // MARK: - Callbacks

    /// Called when an exercise is successfully replaced
    var onReplacement: ((WorkoutExercise, WorkoutExercise) -> Void)?

    // MARK: - Initialization

    init(
        similarityService: ExerciseSimilarityServicing? = nil,
        gymProfileManager: GymProfileManaging? = nil,
        preferenceProvider: (@MainActor (String) -> ExerciseSuggestionPreference)? = nil,
        loadSuggestion: (@MainActor (Exercise) -> LoadPrescription?)? = nil,
        exerciseCountProvider: (@MainActor () -> Int)? = nil
    ) {
        self.similarityService = similarityService ?? ExerciseSimilarityService.shared
        self.gymProfileManager = gymProfileManager ?? GymProfileManager.shared
        self.preferenceProvider = preferenceProvider ?? { ExercisePreferenceManager.shared.getPreference(for: $0) }
        self.loadSuggestion = loadSuggestion ?? { exercise in
            TrainingPlanManager.shared.suggestion(for: exercise, style: .hypertrophy)
        }
        self.exerciseCountProvider = exerciseCountProvider ?? {
            ExerciseDatabase.shared.exercises.count + CustomExerciseStore.shared.exercises.count
        }
    }

    // MARK: - Configuration

    func configure(
        userProfile: UserProfile?,
        currentWorkout: Workout?,
        currentWorkoutExercises: [String]
    ) {
        self.userProfile = userProfile
        self.currentWorkout = currentWorkout
        self.currentWorkoutExercises = currentWorkoutExercises
    }

    // MARK: - Replacement Flow

    func initiateReplacement(for exercise: WorkoutExercise) {
        searchText = ""
        exerciseToReplace = exercise
        loadSimilaritySuggestions()
    }

    func cancelReplacement() {
        exerciseToReplace = nil
        searchText = ""
        similaritySuggestions = []
    }

    // MARK: - Similarity Suggestions

    func loadSimilaritySuggestions() {
        guard let exercise = exerciseToReplace else {
            similaritySuggestions = []
            return
        }

        let availableEquipment = gymProfileManager.activeProfile?.availableEquipment ?? Set(Equipment.allCases)
        let availableMachines = gymProfileManager.activeProfile?.availableMachines ?? []

        similaritySuggestions = similarityService.getReplacementSuggestions(
            for: exercise.exercise,
            excludingWorkoutExercises: currentWorkoutExercises,
            availableEquipment: availableEquipment,
            availableMachines: availableMachines,
            limit: 12
        )
        .filter { preferenceProvider($0.0.name) != .doNotSuggest }
        .sorted { lhs, rhs in
            adjustedScore(lhs) > adjustedScore(rhs)
        }
    }

    /// Similarity nudged by the user's exercise preferences.
    private func adjustedScore(_ suggestion: (Exercise, Double)) -> Double {
        switch preferenceProvider(suggestion.0.name) {
        case .preferMore: return suggestion.1 + 0.1
        case .preferLess: return suggestion.1 - 0.1
        case .normal, .doNotSuggest: return suggestion.1
        }
    }

    var topSuggestions: [(Exercise, Double)] {
        Array(similaritySuggestions.prefix(8))
    }

    // MARK: - Replacement

    /// Swap in a new exercise, keeping the set structure and taking the load from the new
    /// exercise's own history (the old exercise's load doesn't transfer).
    func quickReplace(with newExercise: Exercise) {
        guard let exerciseToReplace = exerciseToReplace else { return }

        let suggestion = loadSuggestion(newExercise)
        let workingSets = exerciseToReplace.sets.filter { $0.setType != .warmup }
        let newSets = workingSets.enumerated().map { index, oldSet in
            ExerciseSet(
                setNumber: index + 1,
                targetReps: suggestion?.reps ?? oldSet.targetReps,
                weight: suggestion?.weight,
                restPeriod: oldSet.restPeriod
            )
        }

        var prescription = exerciseToReplace.prescription
        prescription?.progressionNote = suggestion?.note

        let replacement = WorkoutExercise(
            exercise: newExercise,
            sets: newSets.isEmpty ? [ExerciseSet(setNumber: 1, targetReps: suggestion?.reps ?? 10, weight: suggestion?.weight)] : newSets,
            orderIndex: exerciseToReplace.orderIndex,
            notes: "",
            prescription: prescription
        )

        onReplacement?(exerciseToReplace, replacement)

        self.exerciseToReplace = nil
        searchText = ""
        similaritySuggestions = []
    }

    // MARK: - Helpers

    func similarityColor(for score: Double) -> Color {
        switch score {
        case 0.8...: return .green
        case 0.6..<0.8: return .blue
        case 0.4..<0.6: return .orange
        default: return .gray
        }
    }

    var totalExerciseCount: Int {
        exerciseCountProvider()
    }
}
