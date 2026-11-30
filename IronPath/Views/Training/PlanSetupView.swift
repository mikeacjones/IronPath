import SwiftUI

/// Configures and creates a mesocycle. Defaults come from the user's profile.
struct PlanSetupView: View {
    @Environment(AppState.self) private var appState
    @Environment(DependencyContainer.self) private var dependencies
    @Environment(\.dismiss) private var dismiss

    @State private var daysPerWeek = 4
    @State private var sessionMinutes = 60
    @State private var split: WorkoutSplit = .upperLower
    @State private var style: TrainingStyle = .hypertrophy
    @State private var experience: FitnessLevel = .intermediate
    @State private var accumulationWeeks = 4
    @State private var loaded = false

    private var preview: [SessionFocus] {
        SplitTemplates.sessions(for: split, daysPerWeek: daysPerWeek)
    }

    private var configuration: PlanConfiguration {
        let preferences = appState.userProfile?.workoutPreferences ?? WorkoutPreferences()
        return PlanConfiguration(
            daysPerWeek: daysPerWeek,
            sessionMinutes: sessionMinutes,
            trainingStyle: style,
            split: split,
            experience: experience,
            techniques: preferences.advancedTechniqueSettings,
            preferredRest: preferences.preferredRestTime,
            accumulationWeeks: accumulationWeeks
        )
    }

    private var volumeCapNote: String? {
        let selector = ExerciseSelector.standard(environment: .current(profile: appState.userProfile))
        return MesocyclePlanner(selector: selector).makePlan(configuration: configuration, mesocycle: 0).volumeCapNote
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Days per week: \(daysPerWeek)", value: $daysPerWeek, in: 2...6)
                        .accessibilityIdentifier("plan_days_stepper")
                    Stepper("Session length: \(sessionMinutes) min", value: $sessionMinutes, in: 30...120, step: 5)
                    Picker("Split preference", selection: $split) {
                        ForEach(WorkoutSplit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } header: {
                    Text("Schedule")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Week: " + preview.map(\.name).joined(separator: " · "))
                        if let note = SplitTemplates.adjustmentNote(for: split, daysPerWeek: daysPerWeek) {
                            Text(note)
                        }
                        Text("Each session fits about \(MesocyclePlanner.setBudget(minutes: sessionMinutes)) working sets.")
                        if let note = volumeCapNote {
                            Text(note)
                                .accessibilityIdentifier("plan_volume_cap_note")
                        }
                    }
                }

                Section {
                    Picker("Training style", selection: $style) {
                        ForEach(TrainingStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Experience", selection: $experience) {
                        ForEach(FitnessLevel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } footer: {
                    Text(style.description + ". Experience sets starting and peak volume.")
                }

                Section {
                    Stepper("Building weeks: \(accumulationWeeks)", value: $accumulationWeeks, in: 3...6)
                } header: {
                    Text("Mesocycle")
                } footer: {
                    Text("\(accumulationWeeks) weeks of rising volume and effort (3 → 0 reps in reserve), then 1 deload week. Total \(accumulationWeeks + 1) weeks.")
                }

                Section("How it works") {
                    PrincipleRow(icon: "chart.line.uptrend.xyaxis", title: "Volume ramps up", detail: "Each muscle starts near its minimum effective volume and gains sets weekly toward its maximum adaptive volume, never past what you can recover from.")
                    PrincipleRow(icon: "flame", title: "Effort ramps up", detail: "Stop sets 3 reps short of failure in week 1, getting closer each week.")
                    PrincipleRow(icon: "arrow.up.right", title: "Double progression", detail: "Add reps until you hit the top of the range on every set, then add load.")
                    PrincipleRow(icon: "arrow.down.heart", title: "Deload", detail: "A lighter week clears fatigue. If performance drops early, the plan holds volume or suggests deloading sooner.")
                }
            }
            .navigationTitle("New Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { createPlan() }
                        .accessibilityIdentifier("confirm_create_plan_button")
                }
            }
            .onAppear(perform: loadDefaults)
        }
    }

    private func loadDefaults() {
        guard !loaded else { return }
        loaded = true
        if let current = dependencies.trainingPlanManager.plan?.configuration {
            daysPerWeek = current.daysPerWeek
            sessionMinutes = current.sessionMinutes
            split = current.split
            style = current.trainingStyle
            experience = current.experience
            accumulationWeeks = current.accumulationWeeks
        } else if let profile = appState.userProfile {
            let preferences = profile.workoutPreferences
            daysPerWeek = min(max(preferences.workoutsPerWeek, 2), 6)
            sessionMinutes = min(max(preferences.preferredWorkoutDuration, 30), 120)
            split = preferences.workoutSplit
            style = preferences.trainingStyle
            experience = profile.fitnessLevel
        }
    }

    private func createPlan() {
        dependencies.pendingWorkoutManager.clearPendingWorkout()
        dependencies.trainingPlanManager.createPlan(configuration: configuration, profile: appState.userProfile)
        dismiss()
    }
}

private struct PrincipleRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.blue)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
