import Foundation
import Testing
@testable import IronPath

struct WorkoutVolumeTests {
    @Test
    func workoutTotalVolumeDoesNotDoubleApplyExerciseMultiplier() {
        let exercise = Exercise(
            name: "Dumbbell Bench Press",
            primaryMuscleGroups: [.chest],
            equipment: .dumbbells,
            multiplier: 2.0
        )

        let set = ExerciseSet(
            setNumber: 1,
            targetReps: 10,
            actualReps: 10,
            weight: 50,
            completedAt: Date()
        )

        let workoutExercise = WorkoutExercise(
            exercise: exercise,
            sets: [set],
            orderIndex: 0
        )

        let workout = Workout(
            name: "Push Day",
            exercises: [workoutExercise],
            completedAt: Date()
        )

        #expect(workoutExercise.totalVolume == 1000)
        #expect(workout.totalVolume == 1000)
    }

    @Test
    func warmupsAndUnfinishedSetsAreNotVolume() {
        let exercise = Exercise(name: "Hack Squat", primaryMuscleGroups: [.quads], equipment: .legPress)
        let warmup = ExerciseSet(setNumber: 1, setType: .warmup, targetReps: 8, actualReps: 8, weight: 25, completedAt: Date())
        let working = ExerciseSet(setNumber: 2, targetReps: 10, actualReps: 10, weight: 100, completedAt: Date())
        let unfinished = ExerciseSet(setNumber: 3, targetReps: 10, actualReps: 10, weight: 100)

        let workoutExercise = WorkoutExercise(exercise: exercise, sets: [warmup, working, unfinished], orderIndex: 0)

        #expect(workoutExercise.totalVolume == 1000)
    }
}
