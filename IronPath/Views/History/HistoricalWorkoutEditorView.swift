import SwiftUI

/// Unified editor for logging a past workout or editing an existing one in Workout History.
struct HistoricalWorkoutEditorView: View {
    @Environment(DependencyContainer.self) private var dependencies

    private let editingWorkout: Workout?
    private let onSave: (Workout) -> Void

    /// Create a new historical workout using the active Gym Profile's unit in effect.
    init(onSave: @escaping (Workout) -> Void) {
        self.editingWorkout = nil
        self.onSave = onSave
    }

    /// Edit an existing historical workout, preserving its original unit in effect.
    init(workout: Workout, onSave: @escaping (Workout) -> Void) {
        self.editingWorkout = workout
        self.onSave = onSave
    }

    var body: some View {
        HistoricalWorkoutEditorContent(
            editing: editingWorkout,
            gymProfileManager: dependencies.gymProfileManager,
            workoutDataManager: dependencies.workoutDataManager,
            onSave: onSave
        )
    }
}

private struct HistoricalWorkoutEditorContent: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(DependencyContainer.self) private var dependencies

    @State private var viewModel: HistoricalWorkoutEditorViewModel
    @State private var showingExerciseSelector = false
    @State private var selectedExercise: WorkoutExercise?

    private let onSave: (Workout) -> Void

    init(
        editing workout: Workout?,
        gymProfileManager: GymProfileManaging,
        workoutDataManager: WorkoutDataManaging,
        onSave: @escaping (Workout) -> Void
    ) {
        _viewModel = State(
            initialValue: HistoricalWorkoutEditorViewModel(
                editing: workout,
                gymProfileManager: gymProfileManager,
                workoutDataManager: workoutDataManager
            )
        )
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Workout Details") {
                    TextField("Workout Name", text: $viewModel.workoutName)

                    DatePicker(
                        "Date",
                        selection: $viewModel.workoutDate,
                        in: ...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )

                    HStack {
                        Text("Duration")
                        Spacer()
                        Picker("", selection: $viewModel.workoutDuration) {
                            if let customDuration = viewModel.customDurationOption {
                                Text("\(max(1, Int(round(customDuration / 60)))) min")
                                    .tag(customDuration)
                            }
                            ForEach(HistoricalWorkoutEditorViewModel.durationPresets, id: \.interval) { preset in
                                Text(preset.label).tag(preset.interval)
                            }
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
                        workout: $viewModel.editorViewModel.workout,
                        isLiveWorkout: false,
                        exercisePreferenceManager: dependencies.exercisePreferenceManager,
                        onExerciseTap: { exercise in
                            selectedExercise = exercise
                        },
                        onExerciseReplace: { _ in },
                        onExerciseRemove: { exercise in
                            viewModel.editorViewModel.initiateRemoval(for: exercise)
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
                    if viewModel.exercises.isEmpty {
                        Text("Add exercises to record your workout")
                    }
                }

                Section("Notes") {
                    TextField("Optional notes about this workout", text: $viewModel.notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(viewModel.navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let savedWorkout = viewModel.save()
                        onSave(savedWorkout)
                        dismiss()
                    }
                    .disabled(!viewModel.canSave)
                }
            }
            .sheet(isPresented: $showingExerciseSelector) {
                AddExerciseSheet(
                    existingExercises: viewModel.editorViewModel.existingExerciseNames,
                    userProfile: appState.userProfile
                ) { exercise in
                    viewModel.editorViewModel.addExerciseFromLibrary(exercise)
                    if let lastExercise = viewModel.editorViewModel.workout.exercises.last {
                        selectedExercise = lastExercise
                    }
                }
            }
            .sheet(item: $selectedExercise) { exercise in
                let currentExercise = viewModel.editorViewModel.workout.exercises.first { $0.id == exercise.id } ?? exercise

                ExerciseDetailSheet(
                    exercise: currentExercise,
                    onUpdate: { updatedExercise in
                        viewModel.editorViewModel.updateExercise(updatedExercise)
                        selectedExercise = nil
                    },
                    workoutWeightUnit: viewModel.weightUnit,
                    isLiveWorkout: false,
                    isPendingWorkout: true,
                    showVideosOverride: false,
                    showFormTipsOverride: false
                )
            }
            .alert(
                "Remove Exercise?",
                isPresented: $viewModel.editorViewModel.showRemoveConfirmation,
                presenting: viewModel.editorViewModel.exerciseToRemove
            ) { exercise in
                Button("Remove", role: .destructive) {
                    viewModel.editorViewModel.removeExercise(exercise)
                }
                Button("Cancel", role: .cancel) {
                    viewModel.editorViewModel.cancelRemoval()
                }
            } message: { exercise in
                Text("Remove \(exercise.exercise.name) from this workout?")
            }
        }
    }
}

#Preview("Add Workout") {
    HistoricalWorkoutEditorView { _ in }
        .environment(AppState())
        .environment(DependencyContainer.shared)
}

#Preview("Edit Workout") {
    HistoricalWorkoutEditorView(
        workout: Workout(
            name: "Test Workout",
            exercises: [],
            createdAt: Date(),
            startedAt: Date(),
            completedAt: Date(),
            notes: "",
            isDeload: false
        ),
        onSave: { _ in }
    )
    .environment(AppState())
    .environment(DependencyContainer.shared)
}
