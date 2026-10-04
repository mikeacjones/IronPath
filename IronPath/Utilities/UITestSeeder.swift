import Foundation

/// Seeds the in-memory store for UI tests so flows can start past onboarding.
///
/// Only runs with `-uiTesting`. `-seedOnboarded` creates a profile and a plan;
/// `-seedHistory` also logs the plan's first week so progression has data to work from.
@MainActor
enum UITestSeeder {
    static func seedIfRequested(appState: AppState, dependencies: DependencyContainer) {
        let arguments = ProcessInfo.processInfo.arguments
        guard AppEnvironment.isUITesting, arguments.contains("-seedOnboarded") else { return }

        let profile = UserProfile(
            name: "Test Lifter",
            fitnessLevel: .intermediate,
            goals: [.hypertrophy],
            availableEquipment: Set(Equipment.allCases),
            workoutPreferences: WorkoutPreferences(
                preferredWorkoutDuration: 60,
                workoutsPerWeek: 3,
                trainingStyle: .hypertrophy,
                workoutSplit: .fullBody
            ),
            bodyweightKg: 80
        )
        let manager = dependencies.trainingPlanManager
        let plan = manager.createPlan(configuration: PlanConfiguration(profile: profile), profile: profile)
        appState.completeOnboarding(profile: profile)

        guard arguments.contains("-seedHistory") else { return }
        let start = Date().addingTimeInterval(-6 * 86_400)
        for day in 0..<plan.daysPerWeek {
            guard var workout = manager.workout(for: SessionSlot(week: 0, day: day)) else { continue }
            let date = start.addingTimeInterval(Double(day) * 2 * 86_400)
            for e in workout.exercises.indices {
                for s in workout.exercises[e].sets.indices {
                    workout.exercises[e].sets[s].weight = workout.exercises[e].sets[s].weight ?? 50
                    workout.exercises[e].sets[s].actualReps = workout.exercises[e].sets[s].targetReps
                    workout.exercises[e].sets[s].completedAt = date
                }
            }
            workout.startedAt = date.addingTimeInterval(-3_600)
            workout.completedAt = date
            WorkoutDataManager.shared.saveWorkout(workout)
        }
    }
}
