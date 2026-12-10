import Foundation
import SwiftUI

/// ViewModel for logging a new historical workout or editing an existing one.
///
/// Unit in effect:
/// - Adding a new workout uses the active Gym Profile's preferred weight unit.
/// - Editing an existing workout preserves that workout's original weight unit.
@Observable
@MainActor
final class HistoricalWorkoutEditorViewModel {
    enum Mode {
        case add
        case edit(Workout)
    }

    static let durationPresets: [(interval: TimeInterval, label: String)] = [
        (1800, "30 min"),
        (2700, "45 min"),
        (3600, "1 hour"),
        (5400, "1.5 hours"),
        (7200, "2 hours")
    ]

    // MARK: - State

    let mode: Mode
    var workoutName: String
    var workoutDate: Date
    var workoutDuration: TimeInterval
    var notes: String
    var isDeload: Bool
    var editorViewModel: WorkoutEditorViewModel

    /// Preserves a non-preset duration when editing a workout logged with an exact duration.
    let customDurationOption: TimeInterval?

    // MARK: - Dependencies

    private let workoutDataManager: WorkoutDataManaging

    // MARK: - Computed Properties

    var navigationTitle: String {
        switch mode {
        case .add: "Add Workout"
        case .edit: "Edit Workout"
        }
    }

    var exercises: [WorkoutExercise] {
        editorViewModel.workout.exercises
    }

    var weightUnit: WeightUnit {
        editorViewModel.workout.weightUnit
    }

    var canSave: Bool {
        !workoutName.isEmpty && !exercises.isEmpty
    }

    // MARK: - Initialization

    init(
        editing originalWorkout: Workout? = nil,
        gymProfileManager: GymProfileManaging? = nil,
        workoutDataManager: WorkoutDataManaging? = nil,
        now: Date = Date()
    ) {
        self.workoutDataManager = workoutDataManager ?? WorkoutDataManager.shared

        if let originalWorkout {
            let initialDuration = originalWorkout.duration ?? 3600
            self.mode = .edit(originalWorkout)
            self.workoutName = originalWorkout.name
            self.workoutDate = originalWorkout.completedAt ?? now
            self.workoutDuration = initialDuration
            self.notes = originalWorkout.notes
            self.isDeload = originalWorkout.isDeload
            self.editorViewModel = WorkoutEditorViewModel(workout: originalWorkout)
            self.customDurationOption = Self.durationPresets.contains(where: { $0.interval == initialDuration })
                ? nil
                : initialDuration
        } else {
            let activeUnit = (gymProfileManager ?? GymProfileManager.shared)
                .activeProfile?.preferredWeightUnit ?? .pounds
            let emptyWorkout = Workout(
                name: "",
                exercises: [],
                createdAt: now,
                startedAt: now,
                completedAt: now,
                notes: "",
                isDeload: false,
                weightUnit: activeUnit
            )
            self.mode = .add
            self.workoutName = ""
            self.workoutDate = now
            self.workoutDuration = 3600
            self.notes = ""
            self.isDeload = false
            self.editorViewModel = WorkoutEditorViewModel(workout: emptyWorkout)
            self.customDurationOption = nil
        }
    }

    // MARK: - Persistence

    /// Mark all sets completed for historical entry and persist the workout.
    @discardableResult
    func save() -> Workout {
        let startTime = workoutDate.addingTimeInterval(-workoutDuration)

        var completedExercises = editorViewModel.workout.exercises
        for exerciseIndex in completedExercises.indices {
            for setIndex in completedExercises[exerciseIndex].sets.indices {
                completedExercises[exerciseIndex].sets[setIndex].completeForHistoricalEntry(at: workoutDate)
            }
        }

        let savedWorkout: Workout
        switch mode {
        case .add:
            savedWorkout = Workout(
                name: workoutName,
                exercises: completedExercises,
                exerciseGroups: editorViewModel.workout.exerciseGroups,
                createdAt: workoutDate,
                startedAt: startTime,
                completedAt: workoutDate,
                notes: notes,
                isDeload: isDeload,
                weightUnit: editorViewModel.workout.weightUnit
            )
            workoutDataManager.saveWorkout(savedWorkout)

        case .edit(let originalWorkout):
            savedWorkout = Workout(
                id: originalWorkout.id,
                name: workoutName,
                exercises: completedExercises,
                exerciseGroups: editorViewModel.workout.exerciseGroups,
                createdAt: originalWorkout.createdAt,
                startedAt: startTime,
                completedAt: workoutDate,
                notes: notes,
                isDeload: isDeload,
                estimatedCalories: originalWorkout.estimatedCalories,
                weightUnit: originalWorkout.weightUnit,
                programSession: originalWorkout.programSession
            )
            workoutDataManager.updateWorkout(savedWorkout)
        }

        return savedWorkout
    }
}
