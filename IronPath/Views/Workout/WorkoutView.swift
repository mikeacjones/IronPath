import SwiftUI

// MARK: - Workout View

struct WorkoutView: View {
    @Environment(AppState.self) var appState
    @Environment(DependencyContainer.self) private var dependencies
    @State private var showQuickWorkout = false
    @State private var showPlanSetup = false
    /// Drives the full-screen workout. Owned here (not derived from the active-workout store)
    /// so the completion summary can stay up after the workout is saved and cleared.
    @State private var presentedWorkout: Workout?

    private var planManager: TrainingPlanManager { dependencies.trainingPlanManager }

    private var pendingWorkout: Workout? {
        dependencies.pendingWorkoutManager.pendingWorkout
    }

    var body: some View {
        NavigationStack {
            Group {
                if let workout = pendingWorkout {
                    WorkoutDetailView(
                        workout: workout,
                        onStartWorkout: { updatedWorkout in
                            startWorkout(updatedWorkout)
                        },
                        onRegenerate: {
                            dependencies.pendingWorkoutManager.clearPendingWorkout()
                        },
                        onConvertToNormal: { updatedWorkout in
                            dependencies.pendingWorkoutManager.pendingWorkout = updatedWorkout
                        },
                        onWorkoutUpdated: { updatedWorkout in
                            dependencies.pendingWorkoutManager.pendingWorkout = updatedWorkout
                        }
                    )
                    .id(workout.id)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            if let plan = planManager.plan {
                                PlanSessionCard(
                                    plan: plan,
                                    manager: planManager,
                                    onPreview: { slot in previewPlanSession(slot) },
                                    onStartNextMesocycle: {
                                        planManager.startNextMesocycle(profile: appState.userProfile)
                                    }
                                )
                            } else {
                                CreatePlanCard { showPlanSetup = true }
                            }

                            GlassEffectContainer(spacing: 12) {
                              VStack(spacing: 12) {
                                Button {
                                    showQuickWorkout = true
                                } label: {
                                    Label("Quick Workout", systemImage: "bolt.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                                .controlSize(.large)
                                .accessibilityIdentifier("quick_workout_button")

                                Button {
                                    createEmptyWorkout()
                                } label: {
                                    Label("Build Your Own", systemImage: "hammer")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                                .controlSize(.large)
                                .accessibilityIdentifier("build_your_own_button")
                              }
                            }
                        }
                        .padding()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screenBackdrop()
            .navigationTitle("Workout")
            .toolbar {
                if planManager.plan != nil && pendingWorkout == nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            TrainingPlanView()
                        } label: {
                            Label("Plan", systemImage: "calendar")
                        }
                        .accessibilityIdentifier("view_plan_button")
                    }
                }
            }
            .fullScreenCover(item: $presentedWorkout) { workout in
                NavigationStack {
                    ActiveWorkoutView(workout: workout, userProfile: appState.userProfile, onComplete: { _ in
                        dependencies.pendingWorkoutManager.clearPendingWorkout()
                        presentedWorkout = nil
                    }, onCancel: {
                        dependencies.activeWorkoutManager.cancelWorkout()
                        presentedWorkout = nil
                    })
                }
            }
            .sheet(isPresented: $showQuickWorkout) {
                QuickWorkoutSheet { focus, minutes, isDeload in
                    let workout = planManager.quickWorkout(
                        focus: focus,
                        minutes: minutes,
                        isDeload: isDeload,
                        profile: appState.userProfile
                    )
                    dependencies.pendingWorkoutManager.pendingWorkout = workout
                }
                .environment(appState)
            }
            .sheet(isPresented: $showPlanSetup) {
                PlanSetupView()
                    .environment(appState)
                    .environment(dependencies)
            }
            .onAppear {
                if presentedWorkout == nil, let active = dependencies.activeWorkoutManager.activeWorkout {
                    presentedWorkout = active
                }
            }
        }
    }

    private func startWorkout(_ workout: Workout) {
        dependencies.activeWorkoutManager.startWorkout(workout)
        presentedWorkout = dependencies.activeWorkoutManager.activeWorkout ?? workout
    }

    private func previewPlanSession(_ slot: SessionSlot) {
        guard let workout = planManager.workout(for: slot) else { return }
        dependencies.pendingWorkoutManager.pendingWorkout = workout
    }

    private func createEmptyWorkout() {
        let workout = Workout(
            name: "Custom Workout",
            exercises: [],
            notes: "",
            weightUnit: dependencies.gymProfileManager.activeProfile?.preferredWeightUnit ?? .pounds
        )
        dependencies.pendingWorkoutManager.pendingWorkout = workout
    }
}

// MARK: - Plan Cards

private struct CreatePlanCard: View {
    let onCreate: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 56))
                .foregroundStyle(.blue)
                .accessibilityHidden(true)
            Text("Start a Training Plan")
                .font(.title2.bold())
            Text("Get a multi-week plan that starts at a manageable volume, adds sets and effort each week, and ends with a deload, using evidence-based hypertrophy guidelines.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: onCreate) {
                Label("Create Plan", systemImage: "sparkles.rectangle.stack")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .accessibilityIdentifier("create_plan_button")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .cardSurface(fill: .solidCardFill)
    }
}

private struct PlanSessionCard: View {
    let plan: TrainingPlan
    let manager: TrainingPlanManager
    let onPreview: (SessionSlot) -> Void
    let onStartNextMesocycle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let slot = manager.nextSlot, let session = plan.session(day: slot.day) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(plan.isDeload(week: slot.week) ? "Deload Week" : "Week \(slot.week + 1) of \(plan.accumulationWeeks)")
                            .font(.headline)
                    }
                    Spacer()
                    if let rir = plan.targetRIR(week: slot.week) {
                        Text("\(rir) RIR")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.15))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                            .accessibilityLabel("Target \(rir) \(rir == 1 ? "rep" : "reps") in reserve")
                    } else {
                        Text("Recovery")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.15))
                            .foregroundStyle(.green)
                            .clipShape(Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Label(session.focus.name, systemImage: session.focus.icon)
                        .font(.title2.bold())
                    Text("Session \(slot.day + 1) of \(plan.daysPerWeek) · \(session.exercises.count) exercises")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(session.exercises.map(\.exercise.name).joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if let fatigue = manager.fatigue, fatigue.recommendsDeload, !plan.isDeload(week: slot.week) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Performance is dropping on several muscles", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text("Fatigue is outpacing recovery. Deloading now usually beats pushing through.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Deload Now") { manager.deloadNow() }
                            .buttonStyle(.glass)
                            .tint(.orange)
                            .accessibilityIdentifier("deload_now_button")
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                Button {
                    onPreview(slot)
                } label: {
                    Label("Start Today's Session", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .accessibilityIdentifier("start_plan_session_button")

                Button("Skip This Session") {
                    manager.skip(slot)
                }
                .font(.footnote)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("skip_plan_session_button")
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text("\(plan.name) Complete")
                        .font(.title2.bold())
                    Text("Deload done. The next mesocycle starts back at minimum effective volume with rotated exercises.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(action: onStartNextMesocycle) {
                        Label("Start Next Mesocycle", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("start_next_mesocycle_button")
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding()
        .cardSurface(fill: .solidCardFill)
    }
}
