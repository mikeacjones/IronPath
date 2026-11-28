import Foundation
import SwiftUI

// MARK: - Historical Workout Editor ViewModel

/// State and save rules of the historical workout editor, which adds a past workout or edits a
/// saved one.
///
/// A new workout is recorded in `newWorkoutUnit`, the unit in effect (the active Gym Profile's).
/// An existing workout keeps the unit it was recorded in. Either way `unit` is what the editor
/// shows and what the entered numbers are stored in. Both modes save through `HistoryViewModel`.
@Observable
@MainActor
final class HistoricalWorkoutEditorViewModel {

    // MARK: - Types

    /// Durations offered by the editor, in seconds.
    static let durationOptions: [TimeInterval] = [1800, 2700, 3600, 5400, 7200]

    /// Duration a new workout, or one saved without start and end times, starts with.
    static let defaultDuration: TimeInterval = 3600

    // MARK: - State

    var name: String
    var date: Date
    var duration: TimeInterval
    var notes: String
    var isDeload: Bool

    /// Exercise list editing for the workout being built. Its `workout.weightUnit` is the unit.
    let exerciseEditor: WorkoutEditorViewModel

    /// Set once the editor was saved or cancelled; the view dismisses itself on it.
    private(set) var isFinished = false

    // MARK: - Configuration

    private let original: Workout?
    private let newWorkoutID: UUID
    private let history: HistoryViewModel
    private let now: () -> Date

    // MARK: - Initialization

    /// - Parameters:
    ///   - workout: The saved workout to edit, or nil to add one.
    ///   - newWorkoutUnit: The unit a new workout is recorded in. Ignored when editing.
    init(
        editing workout: Workout? = nil,
        newWorkoutUnit: WeightUnit,
        history: HistoryViewModel,
        now: @escaping () -> Date = Date.init
    ) {
        self.original = workout
        self.newWorkoutID = UUID()
        self.history = history
        self.now = now

        if let workout {
            name = workout.name
            date = workout.completedAt ?? workout.createdAt
            duration = workout.duration ?? Self.defaultDuration
            notes = workout.notes
            isDeload = workout.isDeload
            exerciseEditor = WorkoutEditorViewModel(workout: workout)
        } else {
            name = ""
            date = now()
            duration = Self.defaultDuration
            notes = ""
            isDeload = false
            exerciseEditor = WorkoutEditorViewModel(workout: Workout(name: "", weightUnit: newWorkoutUnit))
        }
    }

    // MARK: - Derived

    var isEditing: Bool {
        original != nil
    }

    var title: String {
        isEditing ? "Edit Workout" : "Add Workout"
    }

    /// The unit the editor shows and stores weights in.
    var unit: WeightUnit {
        exerciseEditor.workout.weightUnit
    }

    /// The editor refuses dates after now.
    var latestDate: Date {
        now()
    }

    /// Needs a name and at least one exercise with a set to record. Exercises without sets
    /// are dropped on save and do not count.
    var canSave: Bool {
        !trimmedName.isEmpty && exerciseEditor.workout.exercises.contains { !$0.sets.isEmpty }
    }

    // MARK: - Actions

    /// Saves the workout through `HistoryViewModel`: a new workout is added, an existing one
    /// replaced under its own id. Returns the saved workout, or nil when `canSave` is false.
    ///
    /// - Every set is completed on `date` with the reps and weight entered (target reps when none).
    /// - A date in the future is saved as now.
    /// - Exercises without sets are left out.
    @discardableResult
    func save() -> Workout? {
        guard !isFinished, canSave else { return nil }

        let completedAt = min(date, now())

        // Work on a copy so dropping empty exercises also repairs groups and order.
        let cleaner = WorkoutEditorViewModel(workout: exerciseEditor.workout)
        for exercise in exerciseEditor.workout.exercises where exercise.sets.isEmpty {
            cleaner.removeExercise(exercise)
        }
        var exercises = cleaner.workout.exercises
        for index in exercises.indices {
            for set in exercises[index].sets {
                exercises[index] = SetLogging.log(
                    .complete(), on: set.id, of: exercises[index], in: .historical, at: completedAt
                ).exercise
            }
        }

        var workout = cleaner.workout
        workout.name = trimmedName
        workout.exercises = exercises
        workout.startedAt = completedAt.addingTimeInterval(-duration)
        workout.completedAt = completedAt
        workout.notes = notes
        workout.isDeload = isDeload

        if let original {
            workout = Workout(
                id: original.id,
                name: workout.name,
                exercises: workout.exercises,
                exerciseGroups: workout.exerciseGroups,
                createdAt: original.createdAt,
                startedAt: workout.startedAt,
                completedAt: workout.completedAt,
                notes: workout.notes,
                claudeGenerationPrompt: original.claudeGenerationPrompt,
                isDeload: workout.isDeload,
                estimatedCalories: original.estimatedCalories,
                weightUnit: original.weightUnit
            )
            history.updateWorkout(workout)
        } else {
            workout = Workout(
                id: newWorkoutID,
                name: workout.name,
                exercises: workout.exercises,
                exerciseGroups: workout.exerciseGroups,
                createdAt: completedAt,
                startedAt: workout.startedAt,
                completedAt: workout.completedAt,
                notes: workout.notes,
                isDeload: workout.isDeload,
                weightUnit: unit
            )
            history.addWorkout(workout)
        }

        isFinished = true
        return workout
    }

    /// Discards the draft. Nothing is saved.
    func cancel() {
        isFinished = true
    }

    // MARK: - Private

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
