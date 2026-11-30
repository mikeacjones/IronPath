import XCTest
@testable import IronPath

@MainActor
final class WatchSessionMapperTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeWorkout() -> Workout {
        Workout(
            name: "Upper · Week 2",
            exercises: [
                WorkoutExercise(exercise: TestData.benchPress, sets: [
                    .createWarmupSet(setNumber: 1, targetReps: 8, weight: 95),
                    TestData.standardSet(number: 2, targetReps: 10, weight: 135),
                    .createDropSet(setNumber: 3, targetReps: 8, weight: 135, numberOfDrops: 1)
                ], orderIndex: 0, prescription: ExercisePrescription(repRangeLower: 8, repRangeUpper: 12, targetRIR: 2, progressionNote: "Add 5 lbs")),
                WorkoutExercise(exercise: TestData.dumbbellCurl, sets: [
                    .createRestPauseSet(setNumber: 1, targetReps: 10, weight: 30, numberOfPauses: 1)
                ], orderIndex: 1),
                WorkoutExercise(exercise: TestData.squat, sets: [
                    .createTimedSet(setNumber: 1, targetDuration: 45)
                ], orderIndex: 2)
            ],
            weightUnit: .pounds,
            programSession: ProgramSessionRef(planID: UUID(), mesocycle: 0, week: 1, day: 2)
        )
    }

    func testSessionDescribesEverySetType() throws {
        let session = try WatchSessionMapper.session(for: makeWorkout(), rounding: StepRounding(step: 2.5))

        XCTAssertEqual(session.subtitle, "Stop 2 reps short of failure")
        XCTAssertEqual(session.weightUnit, "lbs")

        let bench = session.exercises[0]
        XCTAssertEqual(bench.weightStep, 2.5)
        XCTAssertEqual(bench.note, "Add 5 lbs")
        XCTAssertEqual(bench.sets.map(\.kind), [.warmup, .working, .drop])
        XCTAssertEqual(bench.sets.map(\.label), ["Warm-up", "Set 1", "Set 2 · Drop set"])
        XCTAssertEqual(bench.sets[2].steps.map(\.label), ["Start", "Drop 1"])
        XCTAssertEqual(bench.sets[2].steps[0].targetWeight, 135)

        let curl = session.exercises[1].sets[0]
        XCTAssertEqual(curl.kind, .restPause)
        XCTAssertEqual(curl.steps.map(\.targetReps), [10, 5])
        XCTAssertEqual(curl.steps[0].pauseAfterSeconds, 15)

        let hold = session.exercises[2].sets[0]
        XCTAssertEqual(hold.kind, .timed)
        XCTAssertEqual(hold.steps[0].targetSeconds, 45)
    }

    func testOnlyMachineFreeBodyweightExercisesCountAsBodyweight() throws {
        let pushUp = Exercise(name: "Push-Up", primaryMuscleGroups: [.chest], equipment: .bodyweightOnly)
        let hackSquat = Exercise(name: "Hack Squat", primaryMuscleGroups: [.quads], equipment: .bodyweightOnly, specificMachine: .hackSquat)
        let workout = Workout(name: "Mixed", exercises: [
            WorkoutExercise(exercise: pushUp, sets: [TestData.standardSet(number: 1)], orderIndex: 0),
            WorkoutExercise(exercise: hackSquat, sets: [TestData.standardSet(number: 1)], orderIndex: 1),
            WorkoutExercise(exercise: TestData.benchPress, sets: [TestData.standardSet(number: 1)], orderIndex: 2)
        ])
        let session = try WatchSessionMapper.session(for: workout, rounding: StepRounding())
        XCTAssertEqual(session.exercises.map(\.isBodyweight), [true, false, false])
    }

    func testLoggedSessionMapsBackOntoTheOriginalWorkout() throws {
        let original = makeWorkout()
        var session = try WatchSessionMapper.session(for: original, rounding: StepRounding())
        var minute = 0
        while let position = session.nextPosition() {
            minute += 1
            let entry = session.suggestedEntry(at: position)
            session.log(
                position,
                weight: entry.weight.map { $0 + 5 },
                reps: entry.reps.map { $0 - 1 },
                seconds: entry.seconds.map { $0 + 5 },
                at: start.addingTimeInterval(Double(minute) * 60)
            )
        }
        session.startedAt = start
        session.endedAt = start.addingTimeInterval(3_600)
        session.activeCalories = 241.6

        let workout = try WatchSessionMapper.workout(from: WatchSession.decode(session.encoded()))

        XCTAssertEqual(workout.id, original.id)
        XCTAssertEqual(workout.programSession, original.programSession)
        XCTAssertEqual(workout.startedAt, start)
        XCTAssertEqual(workout.completedAt, start.addingTimeInterval(3_600))
        XCTAssertEqual(workout.estimatedCalories, 242)
        XCTAssertTrue(workout.exercises.allSatisfy(\.isCompleted))

        let working = workout.exercises[0].sets[1]
        XCTAssertEqual(working.weight, 140)
        XCTAssertEqual(working.actualReps, 9)

        let drop = try XCTUnwrap(workout.exercises[0].sets[2].dropSetConfig)
        XCTAssertEqual(drop.drops.map(\.actualReps), [7, 7])
        // The drop set starts from the 140 used on the previous set, plus this test's +5.
        XCTAssertEqual(drop.drops[0].actualWeight, 145)
        XCTAssertEqual(workout.exercises[0].sets[2].weight, 145)

        let restPause = workout.exercises[1].sets[0]
        XCTAssertEqual(restPause.weight, 35)
        XCTAssertEqual(restPause.restPauseConfig?.miniSets.map(\.actualReps), [9, 4])

        let timed = workout.exercises[2].sets[0]
        XCTAssertEqual(timed.timedSetConfig?.actualDuration, 50)
        XCTAssertNotNil(timed.completedAt)
    }

    func testPartlyLoggedAdvancedSetsStayIncomplete() throws {
        var session = try WatchSessionMapper.session(for: makeWorkout(), rounding: StepRounding())
        session.log(WatchStepPosition(exercise: 0, set: 2, step: 0), weight: 135, reps: 8, seconds: nil, at: start)

        let workout = try WatchSessionMapper.workout(from: session)
        let drop = workout.exercises[0].sets[2]
        XCTAssertFalse(drop.isCompleted)
        XCTAssertNil(drop.completedAt)
        XCTAssertEqual(drop.dropSetConfig?.drops[0].actualReps, 8)
        XCTAssertTrue(workout.trimmedToLoggedWork().exercises.isEmpty)
    }

    func testUnreadablePayloadThrows() throws {
        var session = try WatchSessionMapper.session(for: makeWorkout(), rounding: StepRounding())
        session.phonePayload = Data("not a workout".utf8)
        XCTAssertThrowsError(try WatchSessionMapper.workout(from: session))
    }
}
