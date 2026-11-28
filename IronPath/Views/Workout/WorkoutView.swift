import SwiftUI

// MARK: - Workout View

struct WorkoutView: View {
    @Environment(AppState.self) var appState
    @Environment(DependencyContainer.self) private var dependencies
    @Environment(\.equipmentLoad) private var load
    @State private var isGeneratingWorkout = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showWorkoutSetup = false

    /// Computed binding for active workout navigation
    private var activeWorkout: Binding<Workout?> {
        Binding(
            get: { (dependencies.activeWorkoutManager as? ActiveWorkoutManager)?.activeWorkout },
            set: { _ in } // Navigation dismissal handled by onComplete/onCancel
        )
    }

    /// Convenience accessor for the pending workout
    private var generatedWorkout: Workout? {
        get { (dependencies.pendingWorkoutManager as? PendingWorkoutManager)?.pendingWorkout }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if isGeneratingWorkout {
                    WorkoutGenerationLoadingView()
                } else if let workout = generatedWorkout {
                    WorkoutDetailView(
                        workout: workout,
                        onStartWorkout: { updatedWorkout in
                            startWorkout(updatedWorkout)
                        },
                        onRegenerate: {
                            dependencies.pendingWorkoutManager.clearPendingWorkout()
                        },
                        onConvertToNormal: { updatedWorkout in
                            (dependencies.pendingWorkoutManager as? PendingWorkoutManager)?.pendingWorkout = updatedWorkout
                        },
                        onWorkoutUpdated: { updatedWorkout in
                            (dependencies.pendingWorkoutManager as? PendingWorkoutManager)?.pendingWorkout = updatedWorkout
                        }
                    )
                } else {
                    VStack(spacing: 30) {
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.system(size: 80))
                            .foregroundStyle(.blue)

                        Text("Ready to workout?")
                            .font(.title)
                            .fontWeight(.bold)

                        Text("Let your AI generate a personalized workout based on your profile, goals, and recent training")
                            .font(.body)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)

                        VStack(spacing: 12) {
                            // Auto-generate button - LLM decides workout type
                            Button {
                                autoGenerateWorkout()
                            } label: {
                                HStack {
                                    Image(systemName: "sparkles")
                                    Text("Auto Generate")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .accessibilityIdentifier("auto_generate_workout_button")

                            // Manual selection button - still AI generated but with options
                            Button {
                                showWorkoutSetup = true
                            } label: {
                                HStack {
                                    Image(systemName: "sparkles")
                                    Text("Generate with Options")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .accessibilityIdentifier("choose_workout_type_button")

                            // Build your own - no AI, empty workout
                            Button {
                                createEmptyWorkout()
                            } label: {
                                HStack {
                                    Image(systemName: "hammer")
                                    Text("Build Your Own")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .accessibilityIdentifier("build_your_own_button")
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Workout")
            .fullScreenCover(item: activeWorkout) { workout in
                NavigationStack {
                    ActiveWorkoutView(workout: workout, userProfile: appState.userProfile, history: dependencies.workoutHistory, onComplete: { _ in
                        _ = dependencies.activeWorkoutManager.completeWorkout()
                        dependencies.pendingWorkoutManager.clearPendingWorkout()
                    }, onCancel: {
                        dependencies.activeWorkoutManager.cancelWorkout()
                    })
                }
            }
            .sheet(isPresented: $showWorkoutSetup) {
                WorkoutSetupView(
                    isGenerating: $isGeneratingWorkout,
                    onGenerate: { workoutType, notes, isDeload, options in
                        generateWorkout(workoutType: workoutType, notes: notes, isDeload: isDeload, options: options)
                    }
                )
                .environment(appState)
            }
            .alert("Error", isPresented: $showError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage)
            }
        }
    }

    private func startWorkout(_ workout: Workout) {
        dependencies.activeWorkoutManager.startWorkout(workout)
    }

    /// Auto-generate a workout - LLM decides the type based on split and history
    private func autoGenerateWorkout() {
        generate(.lifterDecides)
    }

    private func generateWorkout(workoutType: WorkoutType, notes: String, isDeload: Bool = false, options: WorkoutGenerationOptions = WorkoutGenerationOptions()) {
        generate(.type(workoutType, notes: notes, isDeload: isDeload, techniques: options))
    }

    private func generate(_ request: WorkoutRequest) {
        isGeneratingWorkout = true

        let workoutAI = dependencies.workoutAI
        let pendingManager = dependencies.pendingWorkoutManager

        Task {
            do {
                let workout = try await workoutAI.generateWorkout(request)

                await MainActor.run {
                    (pendingManager as? PendingWorkoutManager)?.pendingWorkout = workout
                    isGeneratingWorkout = false
                    showWorkoutSetup = false
                }
            } catch is CancellationError {
                await MainActor.run {
                    isGeneratingWorkout = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                    isGeneratingWorkout = false
                }
            }
        }
    }

    private func createEmptyWorkout() {
        let workout = Workout(
            name: "Custom Workout",
            exercises: [],
            notes: "",
            weightUnit: load.unit
        )
        (dependencies.pendingWorkoutManager as? PendingWorkoutManager)?.pendingWorkout = workout
    }
}
