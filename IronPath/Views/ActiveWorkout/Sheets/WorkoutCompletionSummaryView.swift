import SwiftUI
import OSLog

// MARK: - Workout Completion Summary View

/// Displays a summary of the completed workout with stats, PRs, and Apple Health export
struct WorkoutCompletionSummaryView: View {
    let workout: Workout
    var unlogged: UnloggedWork = .none
    let userProfile: UserProfile?
    let onDismiss: () -> Void

    @Environment(DependencyContainer.self) private var dependencies

    @State private var estimatedCalories: Int?
    @State private var isEstimatingCalories = false
    @State private var isExportingToHealth = false
    @State private var exportSuccess = false
    @State private var exportError: String?
    @State private var showExportError = false
    @State private var healthKitAuthorized = false
    @State private var workoutPRs: [WorkoutPR] = []
    @State private var summary: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    SummarySuccessHeader(workoutName: workout.name)

                    SummaryStatsGrid(
                        workout: workout,
                        estimatedCalories: estimatedCalories,
                        isEstimatingCalories: isEstimatingCalories
                    )

                    if workout.isDeload {
                        DeloadBadge()
                    }

                    if dependencies.appSettings.showWorkoutSummary, let summary {
                        WorkoutSummarySection(summary: summary)
                    }

                    if !workoutPRs.isEmpty {
                        PersonalRecordsSection(
                            workoutPRs: workoutPRs,
                            weightUnit: workout.weightUnit
                        )
                    }

                    AppleHealthExportSection(
                        exportSuccess: exportSuccess,
                        isExportingToHealth: isExportingToHealth,
                        isEstimatingCalories: isEstimatingCalories,
                        onExport: exportToHealth
                    )

                    Spacer(minLength: 40)
                }
            }
            .navigationTitle("Summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDismiss()
                    }
                }
            }
            .alert("Export Failed", isPresented: $showExportError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(exportError ?? "Failed to export workout to Apple Health")
            }
            .task {
                detectPRs()
                estimateCalories()
                buildSummary()
            }
        }
    }

    private func detectPRs() {
        workoutPRs = dependencies.workoutDataManager.detectWorkoutPRs(in: workout)
    }

    private func estimateCalories() {
        let calories = workout.estimatedCalories
            ?? WorkoutInsights.estimatedCalories(for: workout, bodyweightKg: userProfile?.bodyweightKg)
        estimatedCalories = calories
        if workout.estimatedCalories == nil {
            var updatedWorkout = workout
            updatedWorkout.estimatedCalories = calories
            dependencies.workoutDataManager.updateWorkout(updatedWorkout)
        }
    }

    private func buildSummary() {
        let previous = dependencies.workoutDataManager.getWorkoutHistory().last { candidate in
            candidate.id != workout.id
                && candidate.isCompleted
                && !candidate.isDeload
                && candidate.historyDate < workout.historyDate
                && Self.baseName(candidate.name) == Self.baseName(workout.name)
        }
        summary = WorkoutInsights.summary(for: workout, prs: workoutPRs, previous: previous, unlogged: unlogged)
    }

    /// Plan sessions are named "Upper A · Week 2"; compare on the session part only.
    private static func baseName(_ name: String) -> String {
        name.components(separatedBy: " · ").first ?? name
    }

    private func exportToHealth() {
        isExportingToHealth = true

        Task {
            do {
                // Request authorization first
                let authorized = try await HealthKitManager.shared.requestAuthorization()

                guard authorized else {
                    throw HealthKitError.notAuthorized
                }

                // Use estimated calories or fallback
                let calories = Double(estimatedCalories ?? 150)

                try await HealthKitManager.shared.saveWorkout(
                    workout: workout,
                    activeCalories: calories
                )

                await MainActor.run {
                    exportSuccess = true
                    isExportingToHealth = false
                }
            } catch {
                await MainActor.run {
                    exportError = error.localizedDescription
                    showExportError = true
                    isExportingToHealth = false
                }
            }
        }
    }
}
