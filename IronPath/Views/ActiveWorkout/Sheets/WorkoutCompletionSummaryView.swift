import SwiftUI
import OSLog

// MARK: - Workout Completion Summary View

/// Displays a summary of the completed workout with stats, PRs, and Apple Health export
struct WorkoutCompletionSummaryView: View {
    let workout: Workout
    let userProfile: UserProfile?
    let onDismiss: () -> Void

    @Environment(DependencyContainer.self) private var dependencies
    @Environment(WorkoutHistory.self) private var history

    @State private var estimatedCalories: Int?
    @State private var isEstimatingCalories = false
    @State private var isExportingToHealth = false
    @State private var exportSuccess = false
    @State private var exportError: String?
    @State private var showExportError = false
    @State private var healthKitAuthorized = false
    @State private var workoutPRs: [PersonalRecord] = []
    @State private var aiSummary: String?
    @State private var isGeneratingAISummary = false

    var body: some View {
        summary
            .equipmentLoad(showing: workout)
    }

    private var summary: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    SummarySuccessHeader(workoutName: workout.name)

                    // Workout History refuses writes when the stored history can't be read,
                    // so it is never overwritten. Say so instead of implying the save worked.
                    if !history.workouts.contains(where: { $0.id == workout.id }) {
                        Label(
                            "This workout couldn't be saved: your saved workout history couldn't be read. Your existing history was left untouched.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.1))
                        .cornerRadius(12)
                        .padding(.horizontal)
                        .accessibilityIdentifier("workout_not_saved_warning")
                    }

                    SummaryStatsGrid(
                        workout: workout,
                        estimatedCalories: estimatedCalories,
                        isEstimatingCalories: isEstimatingCalories
                    )

                    if workout.isDeload {
                        DeloadBadge()
                    }

                    if dependencies.appSettings.showAIWorkoutSummary {
                        AISummarySection(
                            aiSummary: aiSummary,
                            isGeneratingAISummary: isGeneratingAISummary
                        )
                    }

                    if !workoutPRs.isEmpty {
                        PersonalRecordsSection(workoutPRs: workoutPRs)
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
                async let caloriesTask: () = estimateCalories()
                async let summaryTask: () = generateAISummary()
                _ = await (caloriesTask, summaryTask)
            }
        }
    }

    private func detectPRs() {
        workoutPRs = history.personalRecords(setBy: workout)
    }

    private func estimateCalories() async {
        isEstimatingCalories = true

        let calories = await dependencies.workoutAI.estimatedCalories(for: workout)

        estimatedCalories = calories
        isEstimatingCalories = false

        // Save calories to the workout for history display
        saveCaloriesToWorkout(calories)
    }

    private func saveCaloriesToWorkout(_ calories: Int) {
        var updatedWorkout = workout
        updatedWorkout.estimatedCalories = calories
        history.update(updatedWorkout)
    }

    private func generateAISummary() async {
        isGeneratingAISummary = true

        let summary = await dependencies.workoutAI.summary(of: workout, personalRecords: workoutPRs)

        aiSummary = summary
        isGeneratingAISummary = false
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
