import SwiftUI

// MARK: - Historical Workout Editor

/// Adds a past workout, or edits a saved one when `editing` is given. `onSaved` receives the
/// workout as saved.
///
/// Builds the view model once from the environment: `WorkoutHistory` for saving and the active
/// Gym Profile for the unit of a new workout.
struct HistoricalWorkoutEditor: View {
    @Environment(WorkoutHistory.self) private var history
    @Environment(GymProfiles.self) private var gymProfiles

    private let editing: Workout?
    private let onSaved: ((Workout) -> Void)?

    init(editing workout: Workout? = nil, onSaved: ((Workout) -> Void)? = nil) {
        self.editing = workout
        self.onSaved = onSaved
    }

    var body: some View {
        HistoricalWorkoutEditorContent(
            viewModel: HistoricalWorkoutEditorViewModel(
                editing: editing,
                newWorkoutUnit: gymProfiles.active.preferredWeightUnit,
                history: HistoryViewModel(history: history)
            ),
            onSaved: onSaved
        )
    }
}

private struct HistoricalWorkoutEditorContent: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(DependencyContainer.self) private var dependencies
    @Environment(WorkoutHistory.self) private var history

    @State private var viewModel: HistoricalWorkoutEditorViewModel
    @State private var showingExerciseSelector = false
    @State private var selectedExercise: WorkoutExercise?

    private let onSaved: ((Workout) -> Void)?

    init(viewModel: HistoricalWorkoutEditorViewModel, onSaved: ((Workout) -> Void)?) {
        _viewModel = State(initialValue: viewModel)
        self.onSaved = onSaved
    }

    var body: some View {
        editor
            .equipmentLoad(showing: viewModel.unit)
    }

    private var editor: some View {
        @Bindable var viewModel = viewModel
        @Bindable var exerciseEditor = viewModel.exerciseEditor

        return NavigationStack {
            Form {
                Section("Workout Details") {
                    TextField("Workout Name", text: $viewModel.name)

                    DatePicker(
                        "Date",
                        selection: $viewModel.date,
                        in: ...viewModel.latestDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .accessibilityIdentifier("historical_editor_date")

                    HStack {
                        Text("Duration")
                        Spacer()
                        Picker("", selection: $viewModel.duration) {
                            Text("30 min").tag(TimeInterval(1800))
                            Text("45 min").tag(TimeInterval(2700))
                            Text("1 hour").tag(TimeInterval(3600))
                            Text("1.5 hours").tag(TimeInterval(5400))
                            Text("2 hours").tag(TimeInterval(7200))
                        }
                        .pickerStyle(.menu)
                    }

                    Toggle(isOn: $viewModel.isDeload) {
                        HStack {
                            Image(systemName: "arrow.down.heart")
                                .foregroundStyle(.green)
                            Text("Deload Workout")
                        }
                    }
                }

                Section {
                    DraggableExerciseList(
                        workout: $exerciseEditor.workout,
                        isLiveWorkout: false,
                        exercisePreferenceManager: dependencies.exercisePreferenceManager,
                        onExerciseTap: { exercise in
                            selectedExercise = exercise
                        },
                        onExerciseReplace: { _ in },
                        onExerciseRemove: { exercise in
                            viewModel.exerciseEditor.initiateRemoval(for: exercise)
                        },
                        onSetPreference: { _, _ in },
                        onAddExerciseToGroup: { _ in }
                    )

                    Button {
                        showingExerciseSelector = true
                    } label: {
                        Label("Add Exercise", systemImage: "plus.circle")
                    }
                } header: {
                    Text("Exercises")
                } footer: {
                    if !viewModel.canSave {
                        Text("Add a name and an exercise with at least one set to record your workout")
                    }
                }

                Section("Notes") {
                    TextField("Optional notes about this workout", text: $viewModel.notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(viewModel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        viewModel.cancel()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let saved = viewModel.save() {
                            onSaved?(saved)
                        }
                    }
                    .disabled(!viewModel.canSave)
                    .accessibilityIdentifier("historical_editor_save")
                }
            }
            .onChange(of: viewModel.isFinished) { _, finished in
                if finished { dismiss() }
            }
            .sheet(isPresented: $showingExerciseSelector) {
                AddExerciseSheet(
                    existingExercises: viewModel.exerciseEditor.existingExerciseNames,
                    userProfile: appState.userProfile
                ) { exercise in
                    viewModel.exerciseEditor.addExerciseFromLibrary(exercise)
                    // Open the newly added exercise so its sets can be filled in
                    if let lastExercise = viewModel.exerciseEditor.workout.exercises.last {
                        selectedExercise = lastExercise
                    }
                }
            }
            .sheet(item: $selectedExercise) { exercise in
                // Current version of the exercise, in case it was updated
                let currentExercise = viewModel.exerciseEditor.workout.exercises.first { $0.id == exercise.id } ?? exercise

                ExerciseDetailSheet(
                    exercise: currentExercise,
                    history: history,
                    onUpdate: { updatedExercise in
                        viewModel.exerciseEditor.updateExercise(updatedExercise)
                        selectedExercise = nil
                    },
                    isLiveWorkout: false,
                    isPendingWorkout: true,
                    showVideosOverride: false,
                    showFormTipsOverride: false
                )
            }
            .alert(
                "Remove Exercise?",
                isPresented: $exerciseEditor.showRemoveConfirmation,
                presenting: viewModel.exerciseEditor.exerciseToRemove
            ) { exercise in
                Button("Remove", role: .destructive) {
                    viewModel.exerciseEditor.removeExercise(exercise)
                }
                Button("Cancel", role: .cancel) {
                    viewModel.exerciseEditor.cancelRemoval()
                }
            } message: { exercise in
                Text("Remove \(exercise.exercise.name) from this workout?")
            }
        }
    }
}

#Preview {
    HistoricalWorkoutEditor()
        .environment(AppState())
        .environment(DependencyContainer.shared)
        .environment(DependencyContainer.shared.workoutHistory)
        .gymProfiles(DependencyContainer.shared.gymProfiles, workout: nil)
}
