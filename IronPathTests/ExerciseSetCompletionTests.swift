import XCTest
@testable import IronPath

/// Completing sets of a manually entered historical workout goes through Set Logging's
/// historical session.
final class ExerciseSetCompletionTests: XCTestCase {
    private let completedAt = Date(timeIntervalSince1970: 1_700_000_000)

    private func complete(_ set: ExerciseSet) -> ExerciseSet {
        let exercise = WorkoutExercise(exercise: TestData.benchPress, sets: [set], orderIndex: 0)
        let outcome = SetLogging.log(.complete(), on: set.id, of: exercise, in: .historical, at: completedAt)
        XCTAssertEqual(outcome.followUps, [])
        return outcome.exercise.sets[0]
    }

    func testHistoricalCompletion_CompletesRepBasedSetWithTargetReps() {
        let set = complete(ExerciseSet(setNumber: 1, setType: .standard, targetReps: 10, weight: 135, restPeriod: 90))

        XCTAssertEqual(set.actualReps, 10)
        XCTAssertEqual(set.completedAt, completedAt)
        XCTAssertTrue(set.isCompleted)
    }

    func testHistoricalCompletion_CompletesTimedSetWithActualDuration() {
        let set = complete(ExerciseSet(
            setNumber: 1,
            setType: .timed,
            targetReps: 0,
            actualReps: 12,
            weight: 25,
            restPeriod: 60,
            timedSetConfig: TimedSetConfig(targetDuration: 45, actualDuration: nil, addedWeight: 25)
        ))

        XCTAssertNil(set.actualReps)
        XCTAssertEqual(set.timedSetConfig?.actualDuration, 45)
        XCTAssertEqual(set.completedAt, completedAt)
        XCTAssertTrue(set.isCompleted)
    }

    func testHistoricalCompletion_CreatesTimedConfigWhenMissing() {
        let set = complete(ExerciseSet(setNumber: 1, setType: .timed, targetReps: 0, restPeriod: 60))

        XCTAssertEqual(set.timedSetConfig?.targetDuration, 30)
        XCTAssertEqual(set.timedSetConfig?.actualDuration, 30)
        XCTAssertTrue(set.isCompleted)
    }

    func testHistoricalCompletion_CompletesEveryDropOfADropSet() {
        let set = complete(ExerciseSet.createDropSet(setNumber: 1, targetReps: 8, weight: 100))

        XCTAssertTrue(set.isCompleted)
        XCTAssertEqual(set.completedAt, completedAt)
        XCTAssertEqual(set.dropSetConfig?.drops.compactMap(\.actualReps), [8, 8, 8])
    }

    func testHistoricalCompletion_CompletesEveryMiniSetOfARestPauseSet() {
        let set = complete(ExerciseSet.createRestPauseSet(setNumber: 1, targetReps: 8, weight: 100))

        XCTAssertTrue(set.isCompleted)
        XCTAssertEqual(set.restPauseConfig?.miniSets.compactMap(\.actualReps), [8, 4, 4])
    }
}
