import Foundation
import SwiftUI

// MARK: - History ViewModel

/// ViewModel for managing workout history display and operations
@Observable
@MainActor
final class HistoryViewModel {

    // MARK: - State

    /// Currently selected date for calendar filtering
    var selectedDate: Date = Date()

    /// Whether calendar view is shown
    var showCalendar: Bool = true

    /// Selected workout for detail view
    var selectedWorkout: Workout?

    /// Whether add workout sheet is showing
    var showingAddWorkout: Bool = false

    /// Whether import wizard is showing
    var showingImportWizard: Bool = false

    /// Workout pending deletion confirmation
    var workoutToDelete: Workout?

    /// Whether delete confirmation is showing
    var showingDeleteConfirmation: Bool = false

    // MARK: - Dependencies

    private let history: WorkoutHistory

    // MARK: - Computed Properties

    /// All saved workouts, most recent first
    var workouts: [Workout] {
        history.workouts
    }

    /// Workouts filtered for the selected month
    var workoutsForSelectedMonth: [Workout] {
        let calendar = Calendar.current
        return workouts.filter { workout in
            guard let completedAt = workout.completedAt else { return false }
            return calendar.isDate(completedAt, equalTo: selectedDate, toGranularity: .month)
        }
    }

    /// Set of date components for dates with workouts (for calendar highlighting)
    var workoutDates: Set<DateComponents> {
        Set(workouts.compactMap { workout in
            guard let date = workout.completedAt else { return nil }
            return Calendar.current.dateComponents([.year, .month, .day], from: date)
        })
    }

    /// Workouts to display based on current view mode
    var displayWorkouts: [Workout] {
        let source = showCalendar ? workoutsForSelectedMonth : workouts
        return source.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    /// Display title for workout list section
    var workoutListTitle: String {
        showCalendar ? "Workouts in \(selectedDate.formatted(.dateTime.month(.wide).year()))" : "All Workouts"
    }

    /// Workout statistics, with volume in `unit`
    func stats(in unit: WeightUnit) -> WorkoutStats {
        history.statistics(in: unit)
    }

    /// Whether there are any workouts
    var hasWorkouts: Bool {
        !workouts.isEmpty
    }

    /// Whether display workouts is empty
    var isDisplayEmpty: Bool {
        displayWorkouts.isEmpty
    }

    // MARK: - Initialization

    init(history: WorkoutHistory) {
        self.history = history
    }

    // MARK: - Data Operations

    /// Save a new workout. A workout whose id is already saved is ignored.
    func addWorkout(_ workout: Workout) {
        history.save(workout)
    }

    /// Replace the saved workout with the same id. History re-sorts, so a changed date moves it.
    func updateWorkout(_ workout: Workout) {
        history.update(workout)
    }

    /// Delete a workout
    func deleteWorkout(_ workout: Workout) {
        history.delete(workout.id)
        workoutToDelete = nil
    }

    /// Confirm deletion of a workout
    func confirmDelete(_ workout: Workout) {
        workoutToDelete = workout
        showingDeleteConfirmation = true
    }

    /// Cancel deletion
    func cancelDelete() {
        workoutToDelete = nil
        showingDeleteConfirmation = false
    }

    /// Select a workout for detail view
    func selectWorkout(_ workout: Workout) {
        selectedWorkout = workout
    }

}

// MARK: - History Detail ViewModel

/// ViewModel for managing workout history detail view
@Observable
@MainActor
final class HistoryDetailViewModel {

    // MARK: - State

    /// The workout being viewed/edited
    var workout: Workout

    /// Whether delete confirmation is showing
    var showingDeleteConfirmation: Bool = false

    /// Whether edit sheet is showing
    var showingEditSheet: Bool = false

    // MARK: - Dependencies

    private let history: WorkoutHistory

    // MARK: - Initialization

    init(workout: Workout, history: WorkoutHistory) {
        self.workout = workout
        self.history = history
    }

    // MARK: - Actions

    /// Show the workout as the editor saved it. The editor writes it to history itself.
    func workoutEdited(_ updatedWorkout: Workout) {
        workout = updatedWorkout
    }

    /// Delete the workout
    func deleteWorkout() {
        history.delete(workout.id)
    }

    /// Request edit sheet
    func requestEdit() {
        showingEditSheet = true
    }

    /// Request delete confirmation
    func requestDelete() {
        showingDeleteConfirmation = true
    }
}
