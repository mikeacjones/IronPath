import XCTest
@testable import IronPath

@MainActor
final class WatchSessionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Bench: warm-up + 2 working sets at 135. Curl: one rest-pause set at 30 (3 steps).
    private func makeSession() throws -> WatchSession {
        let workout = Workout(
            name: "Push",
            exercises: [
                WorkoutExercise(exercise: TestData.benchPress, sets: [
                    .createWarmupSet(setNumber: 1, targetReps: 8, weight: 95, restPeriod: 60),
                    TestData.standardSet(number: 2, targetReps: 10, weight: 135),
                    TestData.standardSet(number: 3, targetReps: 10, weight: 135)
                ], orderIndex: 0),
                WorkoutExercise(exercise: TestData.dumbbellCurl, sets: [
                    .createRestPauseSet(setNumber: 1, targetReps: 10, weight: 30, restPeriod: 75, numberOfPauses: 2, pauseDuration: 15)
                ], orderIndex: 1)
            ]
        )
        return try WatchSessionMapper.session(for: workout, rounding: StepRounding())
    }

    func testNextPositionFollowsSetOrderAndWrapsToSkippedExercises() throws {
        var session = try makeSession()
        XCTAssertEqual(session.nextPosition(), WatchStepPosition(exercise: 0, set: 0, step: 0))

        session.log(WatchStepPosition(exercise: 0, set: 0, step: 0), weight: 95, reps: 8, seconds: nil, at: now)
        XCTAssertEqual(session.nextPosition(), WatchStepPosition(exercise: 0, set: 1, step: 0))

        // Jumping ahead to the curl and finishing it should send the lifter back to the bench.
        for step in 0..<3 {
            session.log(WatchStepPosition(exercise: 1, set: 0, step: step), weight: 30, reps: 6, seconds: nil, at: now)
        }
        XCTAssertEqual(session.nextPosition(startingAt: 1), WatchStepPosition(exercise: 0, set: 1, step: 0))
        XCTAssertFalse(session.isFinished)
    }

    func testRestUsesPauseWithinASetAndSetRestBetweenSets() throws {
        var session = try makeSession()
        XCTAssertEqual(session.restAfter(WatchStepPosition(exercise: 0, set: 0, step: 0)), 60)
        XCTAssertEqual(session.restAfter(WatchStepPosition(exercise: 1, set: 0, step: 0)), 15)

        for set in 0..<3 {
            session.log(WatchStepPosition(exercise: 0, set: set, step: 0), weight: 135, reps: 10, seconds: nil, at: now)
        }
        for step in 0..<2 {
            session.log(WatchStepPosition(exercise: 1, set: 0, step: step), weight: 30, reps: 6, seconds: nil, at: now)
        }
        // The last step of the session needs no rest.
        XCTAssertEqual(session.restAfter(WatchStepPosition(exercise: 1, set: 0, step: 2)), 0)
    }

    func testSuggestedWeightCarriesForwardAChangedLoad() throws {
        var session = try makeSession()
        XCTAssertEqual(session.suggestedEntry(at: WatchStepPosition(exercise: 0, set: 1, step: 0)).weight, 135)

        session.log(WatchStepPosition(exercise: 0, set: 1, step: 0), weight: 145, reps: 9, seconds: nil, at: now)
        let next = session.suggestedEntry(at: WatchStepPosition(exercise: 0, set: 2, step: 0))
        XCTAssertEqual(next.weight, 145)
        XCTAssertEqual(next.reps, 10)

        // Warm-ups keep their own target.
        XCTAssertEqual(session.suggestedEntry(at: WatchStepPosition(exercise: 0, set: 0, step: 0)).weight, 95)
    }

    func testRestPauseStepsReuseTheInitialWeight() throws {
        var session = try makeSession()
        session.log(WatchStepPosition(exercise: 1, set: 0, step: 0), weight: 35, reps: 10, seconds: nil, at: now)
        let pause = session.suggestedEntry(at: WatchStepPosition(exercise: 1, set: 0, step: 1))
        XCTAssertEqual(pause.weight, 35)
        XCTAssertEqual(pause.reps, 5)
    }

    func testProgressCounts() throws {
        var session = try makeSession()
        XCTAssertFalse(session.hasLoggedWork)
        XCTAssertEqual(session.totalSetCount, 4)

        session.log(WatchStepPosition(exercise: 1, set: 0, step: 0), weight: 30, reps: 10, seconds: nil, at: now)
        XCTAssertTrue(session.hasLoggedWork)
        XCTAssertEqual(session.loggedSetCount, 0, "A rest-pause set counts once all of its steps are logged")
    }

    func testContextSurvivesEncoding() throws {
        let context = WatchContext(status: .ready, session: try makeSession(), sentAt: now)
        XCTAssertEqual(try WatchContext.decode(context.encoded()), context)
    }
}
