import XCTest
@testable import IronPath

@MainActor
final class MesocyclePlannerTests: XCTestCase {

    private func environment(
        equipment: Set<Equipment> = Set(Equipment.allCases),
        experience: FitnessLevel = .intermediate,
        preference: @escaping (String) -> ExerciseSuggestionPreference = { _ in .normal }
    ) -> TrainingEnvironment {
        TrainingEnvironment(
            availableEquipment: equipment,
            availableMachines: Set(SpecificMachine.allCases),
            customEquipmentIDs: [],
            experience: experience,
            preference: preference
        )
    }

    private func configuration(
        days: Int = 4,
        minutes: Int = 60,
        split: WorkoutSplit = .upperLower,
        experience: FitnessLevel = .intermediate,
        weeks: Int = 4
    ) -> PlanConfiguration {
        PlanConfiguration(
            daysPerWeek: days,
            sessionMinutes: minutes,
            trainingStyle: .hypertrophy,
            split: split,
            experience: experience,
            techniques: AdvancedTechniqueSettings(),
            preferredRest: 90,
            accumulationWeeks: weeks
        )
    }

    private func plan(_ config: PlanConfiguration, mesocycle: Int = 0, env: TrainingEnvironment? = nil) -> TrainingPlan {
        let selector = ExerciseSelector(candidates: ExerciseDatabase.shared.exercises, environment: env ?? environment(experience: config.experience))
        return MesocyclePlanner(selector: selector).makePlan(configuration: config, mesocycle: mesocycle)
    }

    func testEverySplitAndFrequencyProducesFullSessions() {
        for split in WorkoutSplit.allCases {
            for days in 2...6 {
                let result = plan(configuration(days: days, split: split))
                XCTAssertEqual(result.sessions.count, days, "\(split) \(days)")
                for session in result.sessions {
                    XCTAssertFalse(session.exercises.isEmpty, "\(split) \(days) \(session.focus.name)")
                }
            }
        }
    }

    func testWeeklyVolumeRisesAndStaysUnderMRV() {
        let result = plan(configuration())
        for (muscle, weeks) in result.weeklyTargets {
            XCTAssertEqual(weeks, weeks.sorted(), "\(muscle) should not drop week to week")
            XCTAssertLessThanOrEqual(weeks.last ?? 0, VolumeLandmarks.forMuscle(muscle).mrv + 2, "\(muscle)")
        }
        let chest = result.weeklyTargets[.chest] ?? []
        XCTAssertLessThan(chest.first ?? 0, chest.last ?? 0, "Chest volume should ramp")
    }

    func testSessionsFitTheTimeBudget() {
        let config = configuration(days: 3, minutes: 45, split: .fullBody)
        let result = plan(config)
        let budget = MesocyclePlanner.setBudget(minutes: 45)
        for session in result.sessions {
            let week1 = session.exercises.reduce(0) { $0 + $1.sets(forWeek: 0, accumulationWeeks: result.accumulationWeeks) }
            XCTAssertLessThanOrEqual(week1, budget + session.focus.muscles.count, session.focus.name)
        }
    }

    func testSetCapsPerExerciseAndSession() {
        let result = plan(configuration(days: 2, minutes: 120, split: .upperLower, experience: .advanced))
        for session in result.sessions {
            for planned in session.exercises {
                XCTAssertLessThanOrEqual(planned.setsByWeek.max() ?? 0, MesocyclePlanner.maxSetsPerExercise)
            }
        }
    }

    func testCompoundsComeFirst() {
        for session in plan(configuration()).sessions {
            let flags = session.exercises.map(\.exercise.isCompound)
            XCTAssertEqual(flags, flags.sorted { $0 && !$1 }, session.focus.name)
        }
    }

    func testSameMesocycleIsDeterministicAndNextOneRotates() {
        let config = configuration()
        let names: (TrainingPlan) -> [String] = { $0.sessions.flatMap { $0.exercises.map(\.exercise.name) } }
        XCTAssertEqual(names(plan(config, mesocycle: 0)), names(plan(config, mesocycle: 0)))
        XCTAssertNotEqual(names(plan(config, mesocycle: 0)), names(plan(config, mesocycle: 1)))
    }

    func testRespectsEquipmentAndBlockedExercises() {
        let env = environment(equipment: [.dumbbells, .bench], preference: { $0 == "Dumbbell Bench Press" ? .doNotSuggest : .normal })
        let result = plan(configuration(), env: env)
        for exercise in result.sessions.flatMap({ $0.exercises.map(\.exercise) }) {
            XCTAssertTrue([.dumbbells, .bench, .bodyweightOnly].contains(exercise.equipment), exercise.name)
            XCTAssertNotEqual(exercise.name, "Dumbbell Bench Press")
        }
    }

    func testBeginnersDoNotGetAdvancedExercises() {
        let result = plan(configuration(experience: .beginner), env: environment(experience: .beginner))
        XCTAssertFalse(result.sessions.flatMap(\.exercises).contains { $0.exercise.difficulty == .advanced })
    }

    // MARK: - Plan schedule

    func testDeloadWeekHalvesSetsAndHasNoRIR() {
        let result = plan(configuration())
        let planned = result.sessions[0].exercises[0]
        XCTAssertNil(result.targetRIR(week: result.deloadWeek))
        XCTAssertLessThan(planned.sets(forWeek: result.deloadWeek, accumulationWeeks: result.accumulationWeeks), planned.setsByWeek.last ?? 0)
    }

    func testNextSlotWalksThroughWeeksAndHonorsEarlyDeload() {
        var result = plan(configuration(days: 3, split: .fullBody))
        XCTAssertEqual(result.nextSlot(completed: []), SessionSlot(week: 0, day: 0))
        XCTAssertEqual(result.nextSlot(completed: [SessionSlot(week: 0, day: 0)]), SessionSlot(week: 0, day: 1))

        result.earlyDeloadAfterWeek = 0
        let afterWeekOne = Set((0..<3).map { SessionSlot(week: 0, day: $0) })
        XCTAssertEqual(result.nextSlot(completed: afterWeekOne), SessionSlot(week: result.deloadWeek, day: 0))
    }

    func testPlanRoundTripsThroughJSON() throws {
        let original = plan(configuration())
        let decoded = try JSONDecoder().decode(TrainingPlan.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
    }
}
