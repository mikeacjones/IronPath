import Foundation
@testable import IronPath

@MainActor
enum TestStores {
    static func makeStore() -> DocumentStore {
        DocumentStore(container: PersistenceController.makeInMemoryContainer())
    }

    /// A UserDefaults suite that starts empty and is discarded with the test.
    static func makeDefaults(file: String = #file, line: Int = #line) -> UserDefaults {
        let name = "IronPathTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

/// Fixed-increment rounding so progression tests don't depend on gym settings.
@MainActor
struct StepRounding: LoadRounding {
    var step: Double = 5

    func nextWeightUp(from weight: Double, for equipment: Equipment, exerciseName: String?) -> Double {
        (weight / step).rounded(.down) * step + step
    }

    func weightAtOrBelow(_ weight: Double, for equipment: Equipment, exerciseName: String?) -> Double {
        (weight / step).rounded(.down) * step
    }

    func roundToValidWeight(_ weight: Double, for equipment: Equipment, exerciseName: String?) -> Double {
        (weight / step).rounded() * step
    }
}

extension TestData {
    static func loggedWorkout(
        name: String = "Session",
        exercise: Exercise,
        reps: [Int],
        weight: Double,
        daysAgo: Double,
        unit: WeightUnit = .pounds,
        isDeload: Bool = false,
        programSession: ProgramSessionRef? = nil
    ) -> Workout {
        let date = Date().addingTimeInterval(-daysAgo * 86_400)
        let sets = reps.enumerated().map { index, count in
            ExerciseSet(setNumber: index + 1, targetReps: count, actualReps: count, weight: weight, completedAt: date)
        }
        return Workout(
            name: name,
            exercises: [WorkoutExercise(exercise: exercise, sets: sets, orderIndex: 0)],
            createdAt: date,
            startedAt: date.addingTimeInterval(-3_600),
            completedAt: date,
            isDeload: isDeload,
            weightUnit: unit,
            programSession: programSession
        )
    }
}
