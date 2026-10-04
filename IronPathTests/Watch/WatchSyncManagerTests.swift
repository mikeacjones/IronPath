import XCTest
@testable import IronPath

@MainActor
final class WatchSyncManagerTests: XCTestCase {
    private var store: DocumentStore!
    private var workouts: WorkoutDataManager!
    private var planManager: TrainingPlanManager!
    private var pending: MockPendingWorkoutManager!
    private var active: MockActiveWorkoutManager!
    private var sut: WatchSyncManager!

    override func setUp() async throws {
        store = TestStores.makeStore()
        workouts = WorkoutDataManager(store: store)
        planManager = TrainingPlanManager(store: store, workouts: workouts)
        pending = MockPendingWorkoutManager()
        active = MockActiveWorkoutManager()
        sut = WatchSyncManager(
            planManager: planManager,
            workoutData: workouts,
            pending: pending,
            active: active,
            rounding: StepRounding()
        )
    }

    private func createPlan() {
        planManager.createPlan(configuration: PlanConfiguration(
            daysPerWeek: 3,
            sessionMinutes: 60,
            trainingStyle: .hypertrophy,
            split: .fullBody,
            experience: .intermediate,
            techniques: AdvancedTechniqueSettings(),
            preferredRest: 90,
            accumulationWeeks: 4
        ), profile: nil)
    }

    /// Logs every step of the context's session as prescribed and encodes it as the watch would.
    private func finishedResult(from session: WatchSession) throws -> Data {
        var session = session
        let date = Date()
        while let position = session.nextPosition() {
            let entry = session.suggestedEntry(at: position)
            session.log(position, weight: entry.weight ?? 50, reps: entry.reps, seconds: entry.seconds, at: date)
        }
        session.startedAt = date.addingTimeInterval(-3_000)
        session.endedAt = date
        return try session.encoded()
    }

    // MARK: - Context

    func testNoPlanWithoutAPlanOrQueuedWorkout() {
        XCTAssertEqual(sut.makeContext().status, .noPlan)
        XCTAssertNil(sut.makeContext().session)
    }

    func testReadyWithTheNextPlanSessionAndStableAcrossCalls() throws {
        createPlan()
        let context = sut.makeContext()
        XCTAssertEqual(context.status, .ready)
        let session = try XCTUnwrap(context.session)
        XCTAssertFalse(session.exercises.isEmpty)
        XCTAssertEqual(sut.makeContext().session?.id, session.id, "Unchanged inputs shouldn't produce a new workout")
    }

    func testQueuedPhoneWorkoutTakesPriority() {
        createPlan()
        let queued = TestData.sampleWorkout
        pending.pendingWorkout = queued
        XCTAssertEqual(sut.makeContext().session?.id, queued.id)
        XCTAssertEqual(sut.makeContext().session?.name, "Push Day")
    }

    func testWorkoutRunningOnPhone() {
        createPlan()
        active.activeWorkout = TestData.sampleWorkout
        XCTAssertEqual(sut.makeContext().status, .workoutOnPhone)
    }

    func testMesocycleComplete() {
        createPlan()
        while let slot = planManager.nextSlot {
            planManager.skip(slot)
        }
        XCTAssertEqual(sut.makeContext().status, .mesocycleComplete)
    }

    // MARK: - Results

    func testResultIsSavedAndAdvancesThePlan() throws {
        createPlan()
        let firstSlot = try XCTUnwrap(planManager.nextSlot)
        let session = try XCTUnwrap(sut.makeContext().session)

        let saved = try XCTUnwrap(sut.receiveResult(finishedResult(from: session)))

        XCTAssertEqual(workouts.history.map(\.id), [session.id])
        XCTAssertTrue(saved.isCompleted)
        XCTAssertTrue(planManager.completedSlots.contains(firstSlot))
        XCTAssertNotEqual(planManager.nextSlot, firstSlot)
        XCTAssertNotEqual(sut.makeContext().session?.id, session.id)
    }

    func testDuplicateResultIsIgnored() throws {
        createPlan()
        let data = try finishedResult(from: XCTUnwrap(sut.makeContext().session))
        XCTAssertNotNil(sut.receiveResult(data))
        XCTAssertNil(sut.receiveResult(data))
        XCTAssertEqual(workouts.history.count, 1)
    }

    func testResultWithNothingLoggedIsDiscarded() throws {
        createPlan()
        var session = try XCTUnwrap(sut.makeContext().session)
        session.endedAt = Date()
        XCTAssertNil(sut.receiveResult(try session.encoded()))
        XCTAssertTrue(workouts.history.isEmpty)
    }

    func testResultClearsTheMatchingQueuedWorkout() throws {
        createPlan()
        let slot = try XCTUnwrap(planManager.nextSlot)
        pending.pendingWorkout = planManager.workout(for: slot)
        let session = try XCTUnwrap(sut.makeContext().session)
        XCTAssertEqual(session.id, pending.pendingWorkout?.id)

        sut.receiveResult(try finishedResult(from: session))
        XCTAssertNil(pending.pendingWorkout)
    }

    func testResultKeepsAnUnrelatedQueuedWorkout() throws {
        createPlan()
        let session = try XCTUnwrap(sut.makeContext().session)
        pending.pendingWorkout = TestData.sampleWorkout

        sut.receiveResult(try finishedResult(from: session))
        XCTAssertEqual(pending.pendingWorkout?.name, "Push Day")
    }
}
