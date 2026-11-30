import XCTest
@testable import IronPath

@MainActor
final class WorkoutInsightsTests: XCTestCase {
    private let prescription = ExercisePrescription(repRangeLower: 8, repRangeUpper: 12, targetRIR: 2)

    private func exercise(_ name: String, completed: Int, total: Int, weight: Double = 100, reps: Int = 10) -> WorkoutExercise {
        let base = Exercise(name: name, primaryMuscleGroups: [.chest], equipment: .barbell)
        let sets = (0..<total).map { index in
            ExerciseSet(
                setNumber: index + 1,
                targetReps: reps,
                actualReps: index < completed ? reps : nil,
                weight: weight,
                completedAt: index < completed ? Date() : nil
            )
        }
        return WorkoutExercise(exercise: base, sets: sets, orderIndex: 0, prescription: prescription)
    }

    private func workout(_ exercises: [WorkoutExercise], name: String = "Push A") -> Workout {
        Workout(name: name, exercises: exercises, startedAt: Date().addingTimeInterval(-1_800), completedAt: Date())
    }

    func testFullSessionComparesVolumeToLastTime() {
        let previous = workout([exercise("Bench Press", completed: 3, total: 3, weight: 100)])
        let current = workout([exercise("Bench Press", completed: 3, total: 3, weight: 120)])

        let text = WorkoutInsights.summary(for: current, prs: [], previous: previous)

        XCTAssertTrue(text.contains("3 working sets across 1 exercise for"), text)
        XCTAssertTrue(text.contains("20% more volume"), text)
        XCTAssertTrue(text.contains("Every exercise stayed in its rep range"), text)
    }

    func testEndingEarlySkipsVolumeComparisonAndNotesUnloggedWork() {
        let previous = workout([exercise("Bench Press", completed: 3, total: 3), exercise("Fly", completed: 3, total: 3)])
        let current = workout([exercise("Bench Press", completed: 2, total: 3), exercise("Fly", completed: 0, total: 3)])

        let text = WorkoutInsights.summary(for: current, prs: [], previous: previous)

        XCTAssertTrue(text.contains("2 working sets across 1 exercise"), text)
        XCTAssertTrue(text.contains("1 exercise wasn't logged"), text)
        XCTAssertFalse(text.contains("lower than your last"), text)
        XCTAssertTrue(text.contains("Everything you logged stayed in its rep range"), text)
    }

    func testBodyweightSessionOmitsZeroVolume() {
        let previous = workout([exercise("Push-Ups", completed: 3, total: 3, weight: 0)])
        let current = workout([exercise("Push-Ups", completed: 3, total: 3, weight: 0)])

        let text = WorkoutInsights.summary(for: current, prs: [], previous: previous)

        XCTAssertTrue(text.hasPrefix("You finished 3 working sets across 1 exercise."), text)
        XCTAssertFalse(text.contains("volume"), text)
    }

    func testTrimmingKeepsOnlyLoggedWorkAndValidGroups() {
        let bench = exercise("Bench Press", completed: 2, total: 3)
        let fly = exercise("Fly", completed: 0, total: 3)
        let row = exercise("Row", completed: 3, total: 3)
        var session = workout([bench, fly, row])
        session.exerciseGroups = [
            ExerciseGroup(groupType: .superset, exerciseIds: [bench.id, fly.id]),
            ExerciseGroup(groupType: .superset, exerciseIds: [bench.id, row.id])
        ]

        let unlogged = session.unloggedWork
        let trimmed = session.trimmedToLoggedWork()

        XCTAssertEqual(unlogged, UnloggedWork(exercises: 1, sets: 4))
        XCTAssertEqual(trimmed.exercises.map(\.exercise.name), ["Bench Press", "Row"])
        XCTAssertEqual(trimmed.exercises.first?.sets.count, 2)
        XCTAssertEqual(trimmed.exerciseGroups?.map(\.exerciseIds), [[bench.id, row.id]])

        let text = WorkoutInsights.summary(for: trimmed, prs: [], previous: nil, unlogged: unlogged)
        XCTAssertTrue(text.contains("1 exercise wasn't logged"), text)
    }

    func testMissingTheRepRangeIsCalledOut() {
        let current = workout([exercise("Bench Press", completed: 3, total: 3, reps: 6)])

        let text = WorkoutInsights.summary(for: current, prs: [], previous: nil)

        XCTAssertTrue(text.contains("Bench Press fell below its rep range"), text)
    }

    func testCaloriesScaleWithBodyweight() {
        let session = workout([exercise("Bench Press", completed: 3, total: 3)])

        let light = WorkoutInsights.estimatedCalories(for: session, bodyweightKg: 60)
        let heavy = WorkoutInsights.estimatedCalories(for: session, bodyweightKg: 100)

        XCTAssertGreaterThan(heavy, light)
    }
}
