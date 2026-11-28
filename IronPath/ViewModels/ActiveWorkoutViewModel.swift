import Foundation
import SwiftUI

// MARK: - Active Workout ViewModel

/// ViewModel for managing an active workout session
/// Handles workout lifecycle, timing, completion, and the superset sheet swap
@Observable
@MainActor
final class ActiveWorkoutViewModel {

    // MARK: - State

    /// The current workout being performed (synced with editorViewModel)
    var workout: Workout

    /// Start time of the workout session
    var workoutStartTime: Date

    /// Currently selected exercise for detail sheet
    var selectedExercise: WorkoutExercise?

    /// Whether the cancel confirmation dialog is showing
    var showCancelConfirmation: Bool = false

    /// Whether the completion summary sheet is showing
    var showCompletionSummary: Bool = false

    /// The completed workout to display in summary
    var completedWorkoutForSummary: Workout?

    /// Whether we're in the process of finishing (prevents double-tap)
    var isFinishing: Bool = false

    /// Flag to prevent onDisappear from dismissing during superset navigation
    var isNavigatingBetweenExercises: Bool = false

    // MARK: - Task Management

    /// Collection of pending tasks for cleanup on deallocation
    private var pendingTasks: Set<Task<Void, Never>> = []

    // MARK: - Computed Properties

    /// Number of completed exercises
    var completedExercisesCount: Int {
        workout.exercises.filter { $0.isCompleted }.count
    }

    /// Whether all exercises are completed
    var allExercisesCompleted: Bool {
        workout.exercises.allSatisfy { $0.isCompleted }
    }

    /// Total number of exercises
    var totalExercisesCount: Int {
        workout.exercises.count
    }

    // MARK: - Dependencies

    private let activeWorkoutManager: ActiveWorkoutManaging
    private let workoutDataManager: WorkoutDataManaging
    private let restTimerManager: RestTimerManaging
    private let userProfile: UserProfile?

    // MARK: - Callbacks

    /// Called when workout is completed
    var onComplete: ((Workout) -> Void)?

    /// Called when workout is cancelled
    var onCancel: (() -> Void)?

    // MARK: - Initialization

    init(
        workout: Workout,
        userProfile: UserProfile?,
        activeWorkoutManager: ActiveWorkoutManaging? = nil,
        workoutDataManager: WorkoutDataManaging? = nil,
        restTimerManager: RestTimerManaging? = nil
    ) {
        self.workout = workout
        self.userProfile = userProfile
        self.activeWorkoutManager = activeWorkoutManager ?? ActiveWorkoutManager.shared
        self.workoutDataManager = workoutDataManager ?? WorkoutDataManager.shared
        self.restTimerManager = restTimerManager ?? RestTimerManager.shared

        // Use persisted start time from manager, falling back to workout's startedAt or current time
        self.workoutStartTime = self.activeWorkoutManager.workoutStartTime ?? workout.startedAt ?? Date()
    }

    // MARK: - Workout State Persistence

    /// Persist current workout state to survive app restarts
    func persistWorkoutState() {
        activeWorkoutManager.updateWorkout(workout)
    }

    // MARK: - Exercise Updates

    /// Update an exercise in the workout
    func updateExercise(_ updatedExercise: WorkoutExercise, dismissSheet: Bool = true) {
        if let index = workout.exercises.firstIndex(where: { $0.id == updatedExercise.id }) {
            workout.exercises[index] = updatedExercise
        }
        if dismissSheet {
            selectedExercise = nil
        }
        persistWorkoutState()
    }

    /// Handle exercise update from sheet dismissal (via Done button or swipe-to-dismiss)
    /// This method properly handles the case where a stale onDisappear fires from an old sheet
    /// during superset navigation (due to .id() modifier causing view recreation)
    func handleExerciseUpdateFromSheet(_ updatedExercise: WorkoutExercise) {
        // Skip entirely if we're in the middle of navigating between exercises
        guard !isNavigatingBetweenExercises else { return }

        // Check if this update is from a stale sheet (different exercise than currently selected)
        // This happens when .id() changes and SwiftUI destroys the old view, triggering onDisappear
        let isStaleUpdate = selectedExercise != nil && selectedExercise?.id != updatedExercise.id

        // Always persist the exercise data, but only dismiss if it's not a stale update
        updateExercise(updatedExercise, dismissSheet: !isStaleUpdate)
    }

    /// Store an exercise just changed by Set Logging, carry out its follow-ups and move to the next
    /// exercise in the superset when they say so
    func carryOut(_ followUps: [SetLogging.FollowUp], after exercise: WorkoutExercise) {
        // The new state is stored before any move so the sheet swap reads it
        updateExercise(exercise, dismissSheet: false)

        switch SetLogging.carryOut(followUps, rest: restTimerManager) {
        case .next(let id)?:
            showExercise(id)
        case .finished?:
            selectedExercise = nil
        case nil:
            break
        }
    }

    /// The "Next" button in a superset: store the exercise, then swap the sheet to the next
    /// exercise in the group that still has sets to do. No timers change.
    func moveToNextInGroup(after exercise: WorkoutExercise) {
        updateExercise(exercise, dismissSheet: false)
        if let next = workout.nextInGroup(after: exercise.id) {
            showExercise(next.exercise.id)
        } else {
            selectedExercise = nil
        }
    }

    // MARK: - Workout Completion

    /// Finish the workout and save to history
    func finishWorkout() {
        // Prevent double-finishing (e.g., from double-tap)
        guard !isFinishing else { return }
        isFinishing = true

        // Stop any active rest timers and cancel pending notifications
        restTimerManager.skipTimer()
        // Clear user's group rest preference so next workout starts fresh
        restTimerManager.clearGroupRestPreference()

        var completedWorkout = workout
        completedWorkout.completedAt = Date()

        // Set the workout for summary BEFORE saving and showing sheet
        // This ensures the sheet content is ready when it appears
        completedWorkoutForSummary = completedWorkout

        // Save to history
        workoutDataManager.saveWorkout(completedWorkout)

        // The workout is committed to history, so a relaunch must not restore it as
        // active. Only the saved copy goes: clearing the in-memory workout here would
        // dismiss the active-workout screen and the summary sheet with it.
        // WorkoutView completes it when the summary is dismissed (onComplete).
        activeWorkoutManager.clearPersistedWorkout()

        // Show the summary sheet
        showCompletionSummary = true
    }

    /// Cancel the workout
    func cancelWorkout() {
        // Stop any active rest timers and cancel pending notifications
        restTimerManager.skipTimer()
        // Clear user's group rest preference so next workout starts fresh
        restTimerManager.clearGroupRestPreference()
        onCancel?()
    }

    /// Dismiss completion summary and notify completion
    func dismissCompletionSummary() {
        showCompletionSummary = false
        if let completedWorkout = completedWorkoutForSummary {
            onComplete?(completedWorkout)
        }
    }

    /// Reset finishing state (used when summary sheet is dismissed unexpectedly)
    func resetFinishingState() {
        isFinishing = false
    }

    // MARK: - Superset Navigation

    /// Get grouping information for an exercise
    func getGroupInfo(for exercise: WorkoutExercise) -> ExerciseGroupInfo? {
        guard let group = workout.group(for: exercise.id) else { return nil }

        let position = group.position(of: exercise.id) ?? 0
        let isFirst = group.isFirst(exercise.id)
        let isLast = group.isLast(exercise.id)

        return ExerciseGroupInfo(
            group: group,
            position: position,
            isFirst: isFirst,
            isLast: isLast
        )
    }

    /// Get the next exercise in the group that still has incomplete sets (for superset navigation)
    /// Returns nil if all exercises in the superset are fully complete
    func getNextExerciseInGroup(for exercise: WorkoutExercise) -> WorkoutExercise? {
        workout.nextInGroup(after: exercise.id)?.exercise
    }

    /// Swap the exercise sheet to another exercise
    private func showExercise(_ id: WorkoutExercise.ID) {
        // Set flag to prevent onDisappear from calling onUpdate (which would dismiss)
        isNavigatingBetweenExercises = true
        selectedExercise = nil

        let task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            // Get fresh exercise from workout at navigation time
            self.selectedExercise = self.workout.exercises.first { $0.id == id }
            // Reset flag after navigation is complete
            self.isNavigatingBetweenExercises = false
        }

        trackTask(task)
    }

    // MARK: - Task Tracking

    /// Track a task for proper cleanup
    private func trackTask(_ task: Task<Void, Never>) {
        pendingTasks.insert(task)
        Task { [weak self] in
            _ = await task.result
            self?.pendingTasks.remove(task)
        }
    }

    // MARK: - Cleanup

    /// Cancel any pending tasks when the ViewModel is no longer needed
    func cleanup() {
        pendingTasks.forEach { $0.cancel() }
        pendingTasks.removeAll()
    }

    // MARK: - Exercise Selection Helpers

    /// Get the current version of an exercise from the workout
    func getCurrentExercise(_ exercise: WorkoutExercise) -> WorkoutExercise {
        workout.exercises.first { $0.id == exercise.id } ?? exercise
    }

    /// Select an exercise for detail view
    func selectExercise(_ exercise: WorkoutExercise) {
        selectedExercise = exercise
    }

    /// Dismiss the selected exercise
    func dismissSelectedExercise() {
        selectedExercise = nil
    }
}
