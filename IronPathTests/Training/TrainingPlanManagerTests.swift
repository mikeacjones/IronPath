import XCTest
@testable import IronPath

@MainActor
final class TrainingPlanManagerTests: XCTestCase {
    private var store: DocumentStore!
    private var workouts: WorkoutDataManager!
    private var sut: TrainingPlanManager!

    override func setUp() async throws {
        store = TestStores.makeStore()
        workouts = WorkoutDataManager(store: store)
        sut = TrainingPlanManager(store: store, workouts: workouts)
    }

    private var configuration: PlanConfiguration {
        PlanConfiguration(
            daysPerWeek: 3,
            sessionMinutes: 60,
            trainingStyle: .hypertrophy,
            split: .fullBody,
            experience: .intermediate,
            techniques: AdvancedTechniqueSettings(),
            preferredRest: 90,
            accumulationWeeks: 4
        )
    }

    /// Logs the workout the manager builds for `slot`, with every set completed as prescribed.
    @discardableResult
    private func complete(_ slot: SessionSlot, reps: Int? = nil, weight: Double = 100) -> Workout {
        var workout = sut.workout(for: slot)!
        let now = Date()
        for e in workout.exercises.indices {
            for s in workout.exercises[e].sets.indices {
                workout.exercises[e].sets[s].actualReps = reps ?? workout.exercises[e].sets[s].targetReps
                workout.exercises[e].sets[s].weight = workout.exercises[e].sets[s].weight ?? weight
                workout.exercises[e].sets[s].completedAt = now
            }
        }
        workout.startedAt = now.addingTimeInterval(-3_600)
        workout.completedAt = now
        workouts.saveWorkout(workout)
        return workout
    }

    func testCreatePlanPersistsAndIncrementsMesocycle() {
        let first = sut.createPlan(configuration: configuration, profile: nil)
        XCTAssertEqual(first.mesocycle, 0)
        XCTAssertEqual(TrainingPlanManager(store: store, workouts: workouts).plan?.id, first.id)

        let second = sut.startNextMesocycle(profile: nil)
        XCTAssertEqual(second?.mesocycle, 1)
        XCTAssertEqual(store.count(.trainingPlan), 1)
    }

    func testWorkoutIsTaggedAndCarriesPrescription() throws {
        sut.createPlan(configuration: configuration, profile: nil)
        let slot = try XCTUnwrap(sut.nextSlot)
        let workout = try XCTUnwrap(sut.workout(for: slot))

        XCTAssertEqual(workout.programSession?.week, 0)
        XCTAssertEqual(workout.programSession?.day, 0)
        XCTAssertTrue(workout.name.contains("Week 1"))
        XCTAssertFalse(workout.isDeload)
        XCTAssertTrue(workout.exercises.allSatisfy { $0.prescription?.targetRIR == 3 })
    }

    func testCompletingSessionsAdvancesTheSchedule() throws {
        sut.createPlan(configuration: configuration, profile: nil)
        complete(SessionSlot(week: 0, day: 0))
        XCTAssertEqual(sut.nextSlot, SessionSlot(week: 0, day: 1))

        complete(SessionSlot(week: 0, day: 1))
        complete(SessionSlot(week: 0, day: 2))
        XCTAssertEqual(sut.nextSlot, SessionSlot(week: 1, day: 0))
    }

    func testProgressionCarriesIntoNextWeek() throws {
        sut.createPlan(configuration: configuration, profile: nil)
        let week1 = complete(SessionSlot(week: 0, day: 0), weight: 100)
        complete(SessionSlot(week: 0, day: 1))
        complete(SessionSlot(week: 0, day: 2))

        let week2 = try XCTUnwrap(sut.workout(for: SessionSlot(week: 1, day: 0)))
        let first = try XCTUnwrap(week1.exercises.first)
        let next = try XCTUnwrap(week2.exercises.first { $0.exercise.lookupKey == first.exercise.lookupKey })
        let nextWorking = try XCTUnwrap(next.sets.first { $0.setType != .warmup })
        XCTAssertNotNil(nextWorking.weight, "Week 2 should prescribe a load from week 1")
        XCTAssertEqual(next.prescription?.targetRIR, 2)
    }

    func testDeloadNowMidWeekSkipsRestOfWeek() throws {
        sut.createPlan(configuration: configuration, profile: nil)
        complete(SessionSlot(week: 0, day: 0))
        complete(SessionSlot(week: 0, day: 1))
        complete(SessionSlot(week: 0, day: 2))
        complete(SessionSlot(week: 1, day: 0))

        sut.deloadNow()

        let next = try XCTUnwrap(sut.nextSlot)
        XCTAssertTrue(sut.plan!.isDeload(week: next.week))
        let deload = try XCTUnwrap(sut.workout(for: next))
        XCTAssertTrue(deload.isDeload)
        XCTAssertTrue(deload.name.contains("Deload"))
    }

    func testFinishingEveryWeekCompletesTheMesocycle() {
        let plan = sut.createPlan(configuration: configuration, profile: nil)
        for slot in plan.orderedSlots {
            complete(slot)
        }
        XCTAssertTrue(sut.isMesocycleComplete)
        XCTAssertNil(sut.nextSlot)
    }

    func testRegressionHoldsVolumeForThatMuscle() throws {
        let plan = sut.createPlan(configuration: configuration, profile: nil)
        let planned = try XCTUnwrap(plan.sessions[0].exercises.first { $0.setsByWeek[1] > $0.setsByWeek[0] }
            ?? plan.sessions.flatMap(\.exercises).first { $0.setsByWeek[1] > $0.setsByWeek[0] })

        let held = sut.plannedSets(planned, week: 1, regressingMuscles: [planned.targetMuscle])
        let normal = sut.plannedSets(planned, week: 1, regressingMuscles: [])
        XCTAssertEqual(held, planned.setsByWeek[0])
        XCTAssertEqual(normal, planned.setsByWeek[1])
    }

    func testQuickWorkoutFitsDurationAndFocus() {
        let workout = sut.quickWorkout(focus: .upper, minutes: 30, isDeload: false, profile: TestData.sampleUserProfile)
        let workingSets = workout.exercises.flatMap(\.sets).filter { $0.setType != .warmup }.count
        XCTAssertFalse(workout.exercises.isEmpty)
        XCTAssertLessThanOrEqual(workingSets, MesocyclePlanner.setBudget(minutes: 30) + SessionFocus.upper.muscles.count)
        let upperMuscles = Set(SessionFocus.upper.muscles)
        XCTAssertTrue(workout.exercises.allSatisfy { !$0.exercise.primaryMuscleGroups.isDisjoint(with: upperMuscles) })
        XCTAssertNil(workout.programSession)
    }
}
