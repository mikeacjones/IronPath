import XCTest
@testable import IronPath

final class SetLoggingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - Fixtures

    private func exercise(_ name: String = "Bench Press", sets: [ExerciseSet]) -> WorkoutExercise {
        var exercise = TestData.benchPress
        exercise.name = name
        return WorkoutExercise(exercise: exercise, sets: sets, orderIndex: 0)
    }

    private func standard(_ number: Int, rest: TimeInterval = 90, weight: Double? = 100) -> ExerciseSet {
        ExerciseSet(setNumber: number, setType: .standard, targetReps: 10, weight: weight, restPeriod: rest)
    }

    private func warmup(_ number: Int) -> ExerciseSet {
        ExerciseSet.createWarmupSet(setNumber: number, targetReps: 10, weight: 50, restPeriod: 60)
    }

    private func live(_ exercises: [WorkoutExercise], group: ExerciseGroup? = nil) -> SetLogging.Session {
        .live(in: Workout(name: "W", exercises: exercises, exerciseGroups: group.map { [$0] }))
    }

    private func log(
        _ event: SetLogging.Event,
        _ set: ExerciseSet,
        of exercise: WorkoutExercise,
        in session: SetLogging.Session
    ) -> SetLogging.Outcome {
        SetLogging.log(event, on: set.id, of: exercise, in: session, at: now)
    }

    // MARK: - Standard

    func testStandardComplete_RecordsEntryAndRestsUnlessLast() {
        let sets = [standard(1), standard(2)]
        let ex = exercise(sets: sets)

        let outcome = log(.complete(.init(weight: 105, reps: 8)), sets[0], of: ex, in: live([ex]))

        XCTAssertEqual(outcome.exercise.sets[0].weight, 105)
        XCTAssertEqual(outcome.exercise.sets[0].actualReps, 8)
        XCTAssertEqual(outcome.exercise.sets[0].completedAt, now)
        XCTAssertTrue(outcome.exercise.sets[0].isCompleted)
        XCTAssertEqual(outcome.followUps, [.rest(90, exerciseName: "Bench Press", setNumber: 1)])
    }

    func testStandardComplete_LastSetHasNoRest() {
        let sets = [standard(1), standard(2)]
        let ex = exercise(sets: sets)

        let outcome = log(.complete(.init(reps: 8)), sets[1], of: ex, in: live([ex]))

        XCTAssertEqual(outcome.followUps, [])
        XCTAssertTrue(outcome.exercise.sets[1].isCompleted)
    }

    func testStandardComplete_FallsBackToTargetRepsWhenRepsDidNotParse() {
        let sets = [standard(1), standard(2)]
        let ex = exercise(sets: sets)

        let outcome = log(.complete(.init(weight: 100, reps: nil)), sets[0], of: ex, in: live([ex]))

        XCTAssertEqual(outcome.exercise.sets[0].actualReps, 10)
        XCTAssertTrue(outcome.exercise.sets[0].isCompleted)
    }

    func testStandardComplete_KeepsRecordedRepsWhenEntryHasNone() {
        var recorded = standard(1)
        recorded.actualReps = 7
        let ex = exercise(sets: [recorded, standard(2)])

        let outcome = log(.complete(), recorded, of: ex, in: live([ex]))

        XCTAssertEqual(outcome.exercise.sets[0].actualReps, 7)
    }

    func testRecompleteOfCompletedSet_UpdatesValuesWithoutFollowUps() {
        let sets = [standard(1), standard(2)]
        let ex = exercise(sets: sets)
        let session = live([ex])
        let first = log(.complete(.init(reps: 8)), sets[0], of: ex, in: session)

        let again = log(.complete(.init(reps: 9)), sets[0], of: first.exercise, in: session)

        XCTAssertEqual(again.exercise.sets[0].actualReps, 9)
        XCTAssertEqual(again.followUps, [])
    }

    func testUncomplete_StopsRestAndClearsCompletion() {
        let sets = [standard(1), standard(2)]
        let ex = exercise(sets: sets)
        let session = live([ex])
        let done = log(.complete(.init(reps: 8)), sets[0], of: ex, in: session)

        let undone = log(.uncomplete(), sets[0], of: done.exercise, in: session)

        XCTAssertFalse(undone.exercise.sets[0].isCompleted)
        XCTAssertNil(undone.exercise.sets[0].completedAt)
        XCTAssertEqual(undone.followUps, [.stopRest])
    }

    // MARK: - Warm-up

    func testWarmupComplete_RestsUnlessLastAndNeverMovesSuperset() {
        let sets = [warmup(1), standard(2)]
        let ex = exercise(sets: sets)
        let other = exercise("Row", sets: [standard(1)])
        let group = ExerciseGroup(groupType: .superset, exerciseIds: [ex.id, other.id])

        let outcome = log(.complete(), sets[0], of: ex, in: live([ex, other], group: group))

        XCTAssertEqual(outcome.followUps, [.rest(60, exerciseName: "Bench Press", setNumber: 1)])
    }

    func testWarmupComplete_LastSetHasNoRest() {
        let sets = [warmup(1)]
        let ex = exercise(sets: sets)

        XCTAssertEqual(log(.complete(), sets[0], of: ex, in: live([ex])).followUps, [])
    }

    // MARK: - Timed

    func testTimedComplete_RecordsDurationAndFallsBackToTarget() {
        let timed = ExerciseSet.createTimedSet(setNumber: 1, targetDuration: 45, restPeriod: 60)
        let ex = exercise(sets: [timed, standard(2)])
        let session = live([ex])

        let measured = log(.complete(.init(duration: 38)), timed, of: ex, in: session)
        let fallback = log(.complete(), timed, of: ex, in: session)

        XCTAssertEqual(measured.exercise.sets[0].timedSetConfig?.actualDuration, 38)
        XCTAssertEqual(fallback.exercise.sets[0].timedSetConfig?.actualDuration, 45)
        XCTAssertEqual(measured.followUps, [.rest(60, exerciseName: "Bench Press", setNumber: 1)])
    }

    func testTimedStart_StopsRestWithoutChangingTheSet() {
        let timed = ExerciseSet.createTimedSet(setNumber: 1)
        let ex = exercise(sets: [timed])

        let outcome = log(.start, timed, of: ex, in: live([ex]))

        XCTAssertEqual(outcome.exercise, ex)
        XCTAssertEqual(outcome.followUps, [.stopRest])
    }

    func testTimedUncomplete_ClearsDuration() {
        let timed = ExerciseSet.createTimedSet(setNumber: 1)
        let ex = exercise(sets: [timed])
        let session = live([ex])
        let done = log(.complete(.init(duration: 30)), timed, of: ex, in: session)

        let undone = log(.uncomplete(), timed, of: done.exercise, in: session)

        XCTAssertNil(undone.exercise.sets[0].timedSetConfig?.actualDuration)
        XCTAssertFalse(undone.exercise.sets[0].isCompleted)
    }

    // MARK: - Drop sets

    func testDropComplete_PartsCompleteOneByOneAndSetRestsOnTheTransition() {
        let drop = ExerciseSet.createDropSet(setNumber: 1, targetReps: 8, weight: 100, restPeriod: 120)
        let ex = exercise(sets: [drop, standard(2)])
        let session = live([ex])

        // Ticking the last drop first completes nothing and fires nothing
        var outcome = log(.complete(.init(weight: 60, reps: 6), part: 2), drop, of: ex, in: session)
        XCTAssertFalse(outcome.exercise.sets[0].isCompleted)
        XCTAssertNil(outcome.exercise.sets[0].completedAt)
        XCTAssertEqual(outcome.followUps, [])

        outcome = log(.complete(part: 0), drop, of: outcome.exercise, in: session)
        XCTAssertEqual(outcome.followUps, [])

        outcome = log(.complete(part: 1), drop, of: outcome.exercise, in: session)
        XCTAssertTrue(outcome.exercise.sets[0].isCompleted)
        XCTAssertEqual(outcome.exercise.sets[0].completedAt, now)
        XCTAssertEqual(outcome.exercise.sets[0].dropSetConfig?.drops[2].actualWeight, 60)
        XCTAssertEqual(outcome.exercise.sets[0].dropSetConfig?.drops[2].actualReps, 6)
        XCTAssertEqual(outcome.followUps, [.rest(120, exerciseName: "Bench Press", setNumber: 1)])
    }

    func testDropUncompletePart_ReopensTheSet() {
        let drop = ExerciseSet.createDropSet(setNumber: 1, weight: 100)
        let ex = exercise(sets: [drop, standard(2)])
        let session = live([ex])
        let done = log(.complete(), drop, of: ex, in: session)

        let undone = log(.uncomplete(part: 1), drop, of: done.exercise, in: session)

        XCTAssertFalse(undone.exercise.sets[0].isCompleted)
        XCTAssertNil(undone.exercise.sets[0].completedAt)
        XCTAssertEqual(undone.followUps, [.stopRest])
    }

    // MARK: - Rest-pause

    func testRestPauseComplete_NonFinalPartPausesAndFinalPartRests() {
        let rp = ExerciseSet.createRestPauseSet(setNumber: 1, targetReps: 8, weight: 100, restPeriod: 120, numberOfPauses: 2, pauseDuration: 15)
        let ex = exercise(sets: [rp, standard(2)])
        let session = live([ex])

        var outcome = log(.complete(.init(reps: 9), part: 0), rp, of: ex, in: session)
        XCTAssertEqual(outcome.followUps, [.rest(15, exerciseName: "Bench Press", setNumber: 1)])
        XCTAssertEqual(outcome.exercise.sets[0].restPauseConfig?.miniSets[0].actualReps, 9)

        outcome = log(.complete(part: 1), rp, of: outcome.exercise, in: session)
        XCTAssertEqual(outcome.followUps, [.rest(15, exerciseName: "Bench Press", setNumber: 1)])

        outcome = log(.complete(part: 2), rp, of: outcome.exercise, in: session)
        XCTAssertTrue(outcome.exercise.sets[0].isCompleted)
        XCTAssertEqual(outcome.followUps, [.rest(120, exerciseName: "Bench Press", setNumber: 1)])
    }

    func testRestPauseCompleteAsLastSet_StopsTheRunningPause() {
        // Found in the simulator: the pause before a mini-set kept running after the
        // final mini-set of the exercise's last set.
        let rp = ExerciseSet.createRestPauseSet(setNumber: 2, targetReps: 8, weight: 100, restPeriod: 120, numberOfPauses: 2, pauseDuration: 15)
        let ex = exercise(sets: [standard(1), rp])
        let session = live([ex])

        var outcome = log(.complete(part: 0), rp, of: ex, in: session)
        outcome = log(.complete(part: 1), rp, of: outcome.exercise, in: session)
        outcome = log(.complete(part: 2), rp, of: outcome.exercise, in: session)

        XCTAssertTrue(outcome.exercise.sets[1].isCompleted)
        XCTAssertEqual(outcome.followUps, [.stopRest])
    }

    func testRestPauseComplete_WithoutPartCompletesEveryRemainingPartWithoutPauses() {
        let rp = ExerciseSet.createRestPauseSet(setNumber: 1, targetReps: 8, weight: 100, restPeriod: 120)
        let ex = exercise(sets: [rp, standard(2)])
        let session = live([ex])
        let partial = log(.complete(.init(reps: 9), part: 0), rp, of: ex, in: session)

        let outcome = log(.complete(), rp, of: partial.exercise, in: session)

        XCTAssertEqual(outcome.exercise.sets[0].restPauseConfig?.miniSets.compactMap(\.actualReps), [9, 4, 4])
        XCTAssertEqual(outcome.followUps, [.rest(120, exerciseName: "Bench Press", setNumber: 1)])
    }

    // MARK: - Supersets

    private func superset() -> (a: WorkoutExercise, b: WorkoutExercise, group: ExerciseGroup) {
        let a = exercise("Bench Press", sets: [standard(1), standard(2)])
        let b = exercise("Row", sets: [standard(1), standard(2)])
        let group = ExerciseGroup(groupType: .superset, exerciseIds: [a.id, b.id], restAfterGroup: 75)
        return (a, b, group)
    }

    func testSupersetComplete_MovesToNextExerciseWithoutSetRest() {
        let (a, b, group) = superset()

        let outcome = log(.complete(), a.sets[0], of: a, in: live([a, b], group: group))

        XCTAssertEqual(outcome.followUps, [.moveTo(b.id)])
    }

    func testSupersetComplete_WrapAroundStartsRoundRestBeforeTheMove() {
        var (a, b, group) = superset()
        a.sets[0].completedAt = now
        a.sets[0].actualReps = 10
        // b is done with its first set; a moves on to its second
        b.sets[0].completedAt = now
        b.sets[0].actualReps = 10
        let session = live([a, b], group: group)

        // From b (last position) the next exercise with incomplete sets is a, which wraps
        let outcome = log(.complete(), b.sets[1], of: b, in: session)

        XCTAssertEqual(outcome.followUps, [
            .roundRest(75, .superset, exerciseNames: ["Bench Press", "Row"], completedRound: 2),
            .moveTo(a.id)
        ])
    }

    func testSupersetComplete_RoundNumberCountsWarmups() {
        var a = exercise("Bench Press", sets: [warmup(1), standard(2), standard(3)])
        a.sets[0].actualReps = 10
        a.sets[0].completedAt = now
        var b = exercise("Row", sets: [standard(1), standard(2)])
        let group = ExerciseGroup(groupType: .superset, exerciseIds: [b.id, a.id], restAfterGroup: 75)
        b.sets[0].actualReps = 10
        b.sets[0].completedAt = now

        let outcome = log(.complete(), a.sets[1], of: a, in: live([b, a], group: group))

        XCTAssertEqual(outcome.followUps, [
            .roundRest(75, .superset, exerciseNames: ["Row", "Bench Press"], completedRound: 2),
            .moveTo(b.id)
        ])
    }

    func testSupersetComplete_LeavesGroupWhenNothingRemains() {
        var (a, b, group) = superset()
        for i in b.sets.indices {
            b.sets[i].actualReps = 10
            b.sets[i].completedAt = now
        }
        a.sets[0].actualReps = 10
        a.sets[0].completedAt = now

        let outcome = log(.complete(), a.sets[1], of: a, in: live([a, b], group: group))

        XCTAssertEqual(outcome.followUps, [.leaveGroup])
    }

    func testSupersetUncomplete_OnlyStopsRest() {
        let (a, b, group) = superset()

        XCTAssertEqual(log(.uncomplete(), a.sets[0], of: a, in: live([a, b], group: group)).followUps, [.stopRest])
    }

    // MARK: - Historical

    func testHistoricalSession_NeverFollowsUp() {
        let (a, _, _) = superset()
        let rp = ExerciseSet.createRestPauseSet(setNumber: 3)
        let withRP = exercise(sets: a.sets + [rp])

        for set in withRP.sets {
            XCTAssertEqual(SetLogging.log(.complete(), on: set.id, of: withRP, in: .historical, at: now).followUps, [])
            XCTAssertEqual(SetLogging.log(.uncomplete(), on: set.id, of: withRP, in: .historical, at: now).followUps, [])
        }
        XCTAssertEqual(SetLogging.log(.complete(part: 0), on: rp.id, of: withRP, in: .historical, at: now).followUps, [])
    }

    // MARK: - carryOut

    @MainActor
    func testCarryOut_PerformsFollowUpsInOrderAndReturnsTheMove() {
        let rest = MockRestTimerManager()
        let target = UUID()

        let move = SetLogging.carryOut([
            .rest(90, exerciseName: "Bench Press", setNumber: 2),
            .roundRest(75, .superset, exerciseNames: ["Row", "Bench Press"], completedRound: 3),
            .moveTo(target)
        ], rest: rest)

        XCTAssertEqual(move, .next(target))
        XCTAssertEqual(rest.startedTimers.count, 1)
        XCTAssertEqual(rest.startedTimers.first?.duration, 90)
        XCTAssertEqual(rest.groupTimersStarted.count, 1)
        XCTAssertEqual(rest.groupTimersStarted.first?.duration, 75)
        XCTAssertEqual(rest.setNumber, 3)
    }

    @MainActor
    func testCarryOut_StopRestSkipsTheTimerSoTheNotificationIsCancelled() {
        let rest = MockRestTimerManager()
        rest.startTimer(duration: 60, exerciseName: "Bench Press", setNumber: 1)

        let move = SetLogging.carryOut([.stopRest], rest: rest)

        XCTAssertNil(move)
        XCTAssertTrue(rest.wasSkipped)
        XCTAssertFalse(rest.isActive)
    }

    @MainActor
    func testCarryOut_LeaveGroupFinishes() {
        XCTAssertEqual(SetLogging.carryOut([.leaveGroup], rest: MockRestTimerManager()), .finished)
    }
}
