import XCTest
@testable import IronPath

@MainActor
final class MesocyclePlannerTests: XCTestCase {

    private func environment(
        equipment: Set<Equipment> = Set(Equipment.allCases),
        machines: Set<SpecificMachine> = Set(SpecificMachine.allCases),
        experience: FitnessLevel = .intermediate,
        preference: @escaping (String) -> ExerciseSuggestionPreference = { _ in .normal }
    ) -> TrainingEnvironment {
        TrainingEnvironment(
            availableEquipment: equipment,
            availableMachines: machines,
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

    func testThreeDayFullBodyRotatesSmallMusclesTwiceAWeek() {
        let foci = SplitTemplates.sessions(for: .fullBody, daysPerWeek: 3)
        for muscle in MuscleGroup.programmable where muscle != .glutes {
            let frequency = foci.filter { $0.muscles.contains(muscle) }.count
            XCTAssertGreaterThanOrEqual(frequency, 2, "\(muscle)")
        }
        for focus in foci {
            XCTAssertTrue(focus.muscles.contains(.quads) && focus.muscles.contains(.chest) && focus.muscles.contains(.back), focus.name)
        }
    }

    func testTimeCapProtectsBigMusclesStartingVolume() {
        let result = plan(configuration(days: 3, minutes: 60, split: .fullBody))
        for muscle in [MuscleGroup.chest, .back, .quads] {
            let firstWeek = result.weeklyTargets[muscle]?.first ?? 0
            let start = VolumeLandmarks.forMuscle(muscle).startingSets(for: .intermediate)
            XCTAssertGreaterThanOrEqual(firstWeek, start, "\(muscle)")
        }
    }

    func testFitTrimsExcessFirstThenSmallMuscles() {
        var sets: [MuscleGroup: Int] = [.chest: 6, .back: 4, .calves: 4, .abs: 4]
        MesocyclePlanner.fit(&sets, budget: 14, floors: [.chest: 3, .back: 4, .calves: 4, .abs: 4])
        XCTAssertEqual(sets, [.chest: 3, .back: 4, .calves: 4, .abs: 3])

        sets = [.chest: 6, .back: 4, .calves: 4, .abs: 4]
        MesocyclePlanner.fit(&sets, budget: 14, floors: [.chest: 6, .back: 4, .calves: 4, .abs: 4])
        XCTAssertEqual(sets, [.chest: 6, .back: 4, .calves: 2, .abs: 2])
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
        let env = environment(equipment: [.dumbbells, .bench], machines: [], preference: { $0 == "Dumbbell Bench Press" ? .doNotSuggest : .normal })
        let result = plan(configuration(), env: env)
        for exercise in result.sessions.flatMap({ $0.exercises.map(\.exercise) }) {
            XCTAssertTrue([.dumbbells, .bench, .bodyweightOnly].contains(exercise.equipment), exercise.name)
            XCTAssertNotEqual(exercise.name, "Dumbbell Bench Press")
        }
    }

    func testBigMusclesAnchorOnACompound() {
        for split in WorkoutSplit.allCases {
            let result = plan(configuration(split: split))
            for session in result.sessions {
                for muscle in [MuscleGroup.chest, .back, .quads] {
                    let picks = session.exercises.filter { $0.targetMuscle == muscle }
                    guard !picks.isEmpty else { continue }
                    XCTAssertTrue(picks.contains { $0.exercise.isCompound }, "\(split) \(session.focus.name) \(muscle): \(picks.map(\.exercise.name))")
                }
            }
        }
    }

    func testMachineExercisesNeedTheMachine() {
        let env = TrainingEnvironment(
            availableEquipment: [.barbell, .dumbbells, .cables, .bench, .pullUpBar],
            availableMachines: [],
            customEquipmentIDs: [],
            experience: .intermediate,
            preference: { _ in .normal }
        )
        let result = plan(configuration(), env: env)
        let machineExercises = result.sessions.flatMap(\.exercises).filter { $0.exercise.specificMachine != nil }
        XCTAssertTrue(machineExercises.isEmpty, machineExercises.map(\.exercise.name).joined(separator: ", "))
    }

    func testBenchExercisesNeedABench() {
        let env = environment(equipment: [.barbell, .dumbbells, .resistanceBands], machines: [])
        let exercises = plan(configuration(), env: env).sessions.flatMap(\.exercises).map(\.exercise)
        XCTAssertFalse(exercises.isEmpty)
        let benchExercises = exercises.filter(\.requiresBench).map(\.name)
        XCTAssertTrue(benchExercises.isEmpty, benchExercises.joined(separator: ", "))

        let withBench = environment(equipment: [.barbell, .dumbbells, .bench], machines: [])
        XCTAssertTrue(plan(configuration(), env: withBench).sessions.flatMap(\.exercises).contains { $0.exercise.requiresBench })
    }

    func testVolumeCapNoteOnlyWhenSessionsAreTooShort() throws {
        let short = plan(configuration(minutes: 30))
        let note = try XCTUnwrap(short.volumeCapNote)
        XCTAssertTrue(note.contains("30-minute"), note)
        XCTAssertNil(plan(configuration(minutes: 120)).volumeCapNote)
    }

    func testBenchListMatchesBuiltInExercises() {
        let database = ExerciseDatabase.shared
        let builtInKeys = Set(database.exercises.map(\.lookupKey))
        XCTAssertEqual(ExerciseDatabase.benchExerciseKeys.subtracting(builtInKeys), [])
        XCTAssertEqual(database.exercises.filter(\.requiresBench).count, ExerciseDatabase.benchExerciseKeys.count)
        XCTAssertFalse(database.exercises.contains { $0.requiresBench && $0.specificMachine != nil })
    }

    func testRequiresBenchSurvivesEncodingAndDefaultsToFalse() throws {
        let bench = try XCTUnwrap(ExerciseDatabase.shared.exercise(named: "Dumbbell Bench Press"))
        let decoded = try JSONDecoder().decode(Exercise.self, from: JSONEncoder().encode(bench))
        XCTAssertTrue(decoded.requiresBench)

        let legacy = Data(#"{"name":"Old Custom Press","equipment":"Dumbbells"}"#.utf8)
        XCTAssertFalse(try JSONDecoder().decode(Exercise.self, from: legacy).requiresBench)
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
