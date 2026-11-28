import Foundation
import XCTest
@testable import IronPath

@MainActor
final class WorkoutHistoryTests: XCTestCase {

    // MARK: - Fixtures

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    private func day(_ offset: Int) -> Date {
        t0.addingTimeInterval(TimeInterval(offset) * 86_400)
    }

    private func set(
        _ number: Int = 1,
        type: SetType = .standard,
        reps: Int = 5,
        weight: Double?,
        completed: Bool = true,
        at date: Date
    ) -> ExerciseSet {
        ExerciseSet(
            setNumber: number,
            setType: type,
            targetReps: reps,
            actualReps: completed ? reps : nil,
            weight: weight,
            restPeriod: 60,
            completedAt: completed ? date : nil
        )
    }

    private func workout(
        _ name: String = "Workout",
        exercise: Exercise = TestData.benchPress,
        sets: [ExerciseSet]? = nil,
        weight: Double = 100,
        at date: Date,
        unit: WeightUnit = .pounds,
        deload: Bool = false,
        completed: Bool = true
    ) -> Workout {
        Workout(
            name: name,
            exercises: [
                WorkoutExercise(
                    exercise: exercise,
                    sets: sets ?? [set(weight: weight, at: date)],
                    orderIndex: 0
                )
            ],
            createdAt: date,
            startedAt: date.addingTimeInterval(-3600),
            completedAt: completed ? date : nil,
            isDeload: deload,
            weightUnit: unit
        )
    }

    private func names(_ history: WorkoutHistory) -> [String] {
        history.workouts.map(\.name)
    }

    // MARK: - Save

    func testSaveAddsAWorkoutAndWritesThrough() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        let saved = workout("A", at: day(0))

        history.save(saved)

        XCTAssertEqual(history.workouts.map(\.id), [saved.id])
        XCTAssertEqual(storage.stored?.map(\.id), [saved.id])
        XCTAssertEqual(storage.writeCount, 1)
    }

    func testSaveIgnoresAnIdThatIsAlreadySaved() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        let saved = workout("A", at: day(0))
        history.save(saved)

        var changed = saved
        changed.name = "Changed"
        history.save(changed)

        XCTAssertEqual(names(history), ["A"])
        XCTAssertEqual(storage.writeCount, 1)
    }

    func testStorageKeepsOldestFirst() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)

        history.save(workout("New", at: day(2)))
        history.save(workout("Old", at: day(0)))

        XCTAssertEqual(storage.stored?.map(\.name), ["Old", "New"])
    }

    // MARK: - Import

    func testSaveContentsOfIsOneStorageWrite() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        let batch = (0..<10).map { workout("W\($0)", at: day($0)) }

        history.save(contentsOf: batch + [batch[0]])

        XCTAssertEqual(history.workouts.count, 10)
        XCTAssertEqual(storage.writeCount, 1)
    }

    func testSaveContentsOfNothingNewDoesNotWrite() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        let saved = workout("A", at: day(0))
        history.save(saved)

        history.save(contentsOf: [saved])
        history.save(contentsOf: [])

        XCTAssertEqual(storage.writeCount, 1)
    }

    // MARK: - Update and delete

    func testUpdateReplacesTheWorkoutWithTheSameId() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        var saved = workout("A", at: day(0))
        history.save(saved)

        saved.name = "Renamed"
        history.update(saved)

        XCTAssertEqual(names(history), ["Renamed"])
        XCTAssertEqual(storage.stored?.map(\.name), ["Renamed"])
        XCTAssertEqual(storage.writeCount, 2)
    }

    func testUpdateOfAnUnknownIdDoesNothing() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)

        history.update(workout("Ghost", at: day(0)))

        XCTAssertTrue(history.workouts.isEmpty)
        XCTAssertEqual(storage.writeCount, 0)
    }

    func testUpdateResortsWhenTheDateChanges() {
        let history = WorkoutHistory.inMemory()
        var a = workout("A", at: day(0))
        history.save(a)
        history.save(workout("B", at: day(1)))

        a.completedAt = day(5)
        history.update(a)

        XCTAssertEqual(names(history), ["A", "B"])
    }

    func testDeleteRemovesTheWorkout() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        let a = workout("A", at: day(0))
        let b = workout("B", at: day(1))
        history.save(contentsOf: [a, b])

        history.delete(a.id)

        XCTAssertEqual(names(history), ["B"])
        XCTAssertEqual(storage.stored?.map(\.name), ["B"])
    }

    func testDeleteOfAnUnknownIdDoesNothing() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)

        history.delete(UUID())

        XCTAssertEqual(storage.writeCount, 0)
    }

    // MARK: - Ordering and cap

    func testWorkoutsAreMostRecentFirstByDateNotInsertionOrder() {
        let history = WorkoutHistory.inMemory()

        history.save(workout("Middle", at: day(5)))
        history.save(workout("Newest", at: day(9)))
        history.save(workout("Back-dated", at: day(1)))

        XCTAssertEqual(names(history), ["Newest", "Middle", "Back-dated"])
    }

    func testLoadedHistoryIsSortedWhateverOrderItIsStoredIn() {
        let history = WorkoutHistory.inMemory([
            workout("Middle", at: day(5)),
            workout("Oldest", at: day(1)),
            workout("Newest", at: day(9))
        ])

        XCTAssertEqual(names(history), ["Newest", "Middle", "Oldest"])
    }

    func testHistoryIsNotCapped() {
        let history = WorkoutHistory.inMemory((1...150).map { workout("W\($0)", at: day($0)) })
        XCTAssertEqual(history.workouts.count, 150)

        history.save(workout("Newest", at: day(500)))
        history.save(workout("Ancient", at: day(0)))

        XCTAssertEqual(history.workouts.count, 152)
        XCTAssertTrue(names(history).contains("W1"))
        XCTAssertTrue(names(history).contains("Ancient"))
    }

    func testSaveAndUpdateStampModifiedAtFromTheClock() {
        let storage = InMemoryWorkoutHistoryStorage()
        var clock = day(10)
        let history = WorkoutHistory(storage: storage, now: { clock })
        let saved = workout("A", at: day(0))

        history.save(saved)
        XCTAssertEqual(history.workouts.first?.modifiedAt, day(10))

        clock = day(11)
        var edited = saved
        edited.name = "Edited"
        history.update(edited)

        XCTAssertEqual(history.workouts.first?.modifiedAt, day(11))
        XCTAssertEqual(storage.stored?.first?.modifiedAt, day(11))
    }

    // MARK: - Sessions

    func testSessionsAreMostRecentFirstAndLimited() {
        let history = WorkoutHistory.inMemory((0..<8).map { workout("W\($0)", weight: Double(100 + $0), at: day($0)) })

        let sessions = history.sessions(of: "Bench Press")

        XCTAssertEqual(sessions.count, 5)
        XCTAssertEqual(sessions.first?.sets.first?.weight, 107)
        XCTAssertEqual(history.sessions(of: "Bench Press", limit: 2).count, 2)
    }

    func testSessionsLeaveOutDeloadsUnlessAsked() {
        let history = WorkoutHistory.inMemory([
            workout("Normal", weight: 100, at: day(0)),
            workout("Deload", weight: 60, at: day(1), deload: true)
        ])

        XCTAssertEqual(history.sessions(of: "Bench Press").map { $0.sets.first?.weight }, [100])
        let all = history.sessions(of: "Bench Press", includingDeloads: true)
        XCTAssertEqual(all.map { $0.sets.first?.weight }, [60, 100])
        XCTAssertEqual(all.map(\.isDeload), [true, false])
    }

    func testSessionsMatchNamesCaseInsensitivelyAndKeepTheWorkoutUnit() {
        let history = WorkoutHistory.inMemory([workout(weight: 60, at: day(0), unit: .kilograms)])

        let sessions = history.sessions(of: "bENCH pRESS")

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions.first?.unit, .kilograms)
        XCTAssertEqual(sessions.first?.date, day(0))
    }

    func testSessionsNeedACompletedSetAndListOnlyCompletedSets() {
        let partly = workout(
            sets: [set(1, weight: 100, at: day(1)), set(2, weight: 100, completed: false, at: day(1))],
            at: day(1)
        )
        let untouched = workout(sets: [set(weight: 100, completed: false, at: day(2))], at: day(2))
        let history = WorkoutHistory.inMemory([partly, untouched])

        let sessions = history.sessions(of: "Bench Press")

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions.first?.sets.count, 1)
    }

    // MARK: - Suggested weight

    private func load(_ unit: WeightUnit = .pounds) -> EquipmentLoad {
        EquipmentLoad(profile: .defaultProfile, unit: unit)
    }

    func testSuggestedWeightIsTheAverageWorkingWeightPlusTwoAndAHalfPercent() {
        // The warm-up and the set without a weight are not counted.
        let history = WorkoutHistory.inMemory([workout(
            sets: [
                set(1, type: .warmup, weight: 40, at: day(0)),
                set(2, weight: 100, at: day(0)),
                set(3, weight: 120, at: day(0)),
                set(4, weight: nil, at: day(0))
            ],
            at: day(0)
        )])

        let suggested = history.suggestedWeight(for: "Bench Press", on: .bodyweightOnly, load: load())

        XCTAssertEqual(try XCTUnwrap(suggested), 110 * 1.025, accuracy: 0.0001)
    }

    func testSuggestedWeightIsLoadableOnTheEquipment() throws {
        let history = WorkoutHistory.inMemory([workout(weight: 103, at: day(0))])
        let load = load()

        let suggested = try XCTUnwrap(history.suggestedWeight(for: "Bench Press", on: .barbell, load: load))

        XCTAssertTrue(load.on(.barbell, exercise: "Bench Press").isLoadable(suggested))
        XCTAssertEqual(suggested, load.on(.barbell, exercise: "Bench Press").nearest(to: 103 * 1.025))
    }

    func testSuggestedWeightConvertsFromTheSessionUnit() throws {
        let history = WorkoutHistory.inMemory([workout(weight: 100, at: day(0), unit: .kilograms)])

        let suggested = try XCTUnwrap(
            history.suggestedWeight(for: "Bench Press", on: .bodyweightOnly, load: load(.pounds))
        )

        XCTAssertEqual(suggested, WeightUnit.convert(100, from: .kilograms, to: .pounds) * 1.025, accuracy: 0.0001)
    }

    func testSuggestedWeightUsesTheLatestSessionByDateNotInsertionOrder() throws {
        let history = WorkoutHistory.inMemory()
        history.save(workout(weight: 200, at: day(10)))
        history.save(workout(weight: 100, at: day(1)))

        let suggested = try XCTUnwrap(history.suggestedWeight(for: "Bench Press", on: .bodyweightOnly, load: load()))

        XCTAssertEqual(suggested, 205, accuracy: 0.0001)
    }

    func testSuggestedWeightIgnoresDeloadSessions() throws {
        let history = WorkoutHistory.inMemory([
            workout(weight: 200, at: day(0)),
            workout(weight: 100, at: day(5), deload: true)
        ])

        let suggested = try XCTUnwrap(history.suggestedWeight(for: "bench press", on: .bodyweightOnly, load: load()))

        XCTAssertEqual(suggested, 205, accuracy: 0.0001)
    }

    func testSuggestedWeightIsNilWithoutAUsableSession() {
        let warmupOnly = workout(sets: [set(type: .warmup, weight: 40, at: day(0))], at: day(0))
        let history = WorkoutHistory.inMemory([warmupOnly, workout(weight: 50, at: day(1), deload: true)])

        XCTAssertNil(history.suggestedWeight(for: "Bench Press", on: .barbell, load: load()))
        XCTAssertNil(history.suggestedWeight(for: "Unknown", on: .barbell, load: load()))
    }

    // MARK: - Personal records

    func testPersonalRecordsInAUnitAreOnePerExerciseHeaviestFirstWithoutDeloads() {
        let history = WorkoutHistory.inMemory([
            workout(exercise: TestData.benchPress, weight: 100, at: day(0)),
            workout(exercise: TestData.benchPress, weight: 110, at: day(1)),
            workout(exercise: TestData.benchPress, weight: 300, at: day(2), deload: true),
            workout(exercise: TestData.squat, weight: 200, at: day(3)),
            workout(exercise: TestData.dumbbellCurl, weight: 20, at: day(4), unit: .kilograms)
        ])

        let records = history.personalRecords(in: .pounds)

        XCTAssertEqual(records.map(\.exerciseName), ["Barbell Squat", "Bench Press", "Dumbbell Curl"])
        XCTAssertEqual(records[1].value, 110)
        XCTAssertEqual(records[1].reps, 5)
        XCTAssertEqual(records[1].date, day(1))
        XCTAssertEqual(records[2].value, WeightUnit.convert(20, from: .kilograms, to: .pounds), accuracy: 0.0001)
        XCTAssertEqual(history.personalRecords(in: .kilograms)[0].value, WeightUnit.convert(200, from: .pounds, to: .kilograms), accuracy: 0.0001)
    }

    func testPersonalRecordsCountOnlyCompletedSetsWithAWeight() {
        let history = WorkoutHistory.inMemory([workout(
            sets: [set(1, weight: 100, at: day(0)), set(2, weight: 500, completed: false, at: day(0)), set(3, weight: nil, at: day(0))],
            at: day(0)
        )])

        XCTAssertEqual(history.personalRecords(in: .pounds).first?.value, 100)
    }

    func testPersonalRecordsSetByAWorkoutBeatTheRestOfTheHistory() {
        let earlier = workout("Earlier", weight: 100, at: day(0))
        let current = workout("Current", sets: [set(1, reps: 5, weight: 110, at: day(1)), set(2, reps: 5, weight: 110, at: day(1))], at: day(1))
        let history = WorkoutHistory.inMemory([earlier, current])

        let records = history.personalRecords(setBy: current)

        XCTAssertEqual(records.map(\.kind), [.weight, .volume])
        XCTAssertEqual(records[0].value, 110)
        XCTAssertEqual(records[0].previous, 100)
        XCTAssertEqual(records[1].value, 1100)
        XCTAssertEqual(records[1].previous, 500)
    }

    func testPersonalRecordsSetByAWorkoutSkipTheWorkoutItselfAndNeedAStrictImprovement() {
        let earlier = workout("Earlier", weight: 100, at: day(0))
        let current = workout("Current", weight: 100, at: day(1))
        let history = WorkoutHistory.inMemory([earlier, current])

        XCTAssertEqual(history.personalRecords(setBy: current), [])
    }

    func testFirstTimeExerciseGetsAWeightRecordAndNoVolumeRecord() {
        let first = workout("First", weight: 100, at: day(0))
        let history = WorkoutHistory.inMemory([first])

        let records = history.personalRecords(setBy: first)

        XCTAssertEqual(records.map(\.kind), [.weight])
        XCTAssertNil(records.first?.previous)
    }

    func testDeloadWorkoutsSetNoRecordsAndAreNotComparedAgainst() {
        let deload = workout("Deload", weight: 300, at: day(0), deload: true)
        let normal = workout("Normal", weight: 100, at: day(1))
        let history = WorkoutHistory.inMemory([deload, normal])

        XCTAssertEqual(history.personalRecords(setBy: deload), [])
        let records = history.personalRecords(setBy: normal)
        XCTAssertEqual(records.map(\.kind), [.weight])
        XCTAssertNil(records.first?.previous)
    }

    func testPersonalRecordsSetByAWorkoutCompareAcrossUnits() {
        let earlier = workout("Earlier", weight: 100, at: day(0), unit: .pounds)
        // 50 kg is about 110 lbs: a record in kg terms (45.36 kg before).
        let current = workout("Current", weight: 50, at: day(1), unit: .kilograms)
        let history = WorkoutHistory.inMemory([earlier, current])

        let records = history.personalRecords(setBy: current)

        XCTAssertEqual(records.first?.value, 50)
        XCTAssertEqual(try XCTUnwrap(records.first?.previous), WeightUnit.convert(100, from: .pounds, to: .kilograms), accuracy: 0.0001)
    }

    // MARK: - Statistics

    func testStatisticsUseTheInjectedClockAndCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        calendar.firstWeekday = 1
        // Tuesday 2023-11-14 22:13 UTC; the week began Sunday 2023-11-12 00:00 UTC.
        let now = t0
        let weekStart = Date(timeIntervalSince1970: 1_699_747_200)
        let history = WorkoutHistory.inMemory([
            workout("Today", at: now.addingTimeInterval(-3600)),
            workout("Sunday", at: weekStart.addingTimeInterval(10)),
            workout("Last week", at: weekStart.addingTimeInterval(-10)),
            workout("Unfinished", at: weekStart.addingTimeInterval(20), completed: false)
        ], now: { now }, calendar: calendar)

        let stats = history.statistics(in: .kilograms)

        XCTAssertEqual(stats.totalWorkouts, 3)
        XCTAssertEqual(stats.workoutsThisWeek, 2)
        XCTAssertEqual(stats.totalVolume, 3 * WeightUnit.convert(500, from: .pounds, to: .kilograms), accuracy: 0.0001)
        XCTAssertEqual(stats.averageWorkoutDuration, 3600)
        XCTAssertEqual(stats.weightUnit, .kilograms)
    }

    func testStatisticsOfAnEmptyHistoryAreZero() {
        let stats = WorkoutHistory.inMemory().statistics(in: .pounds)

        XCTAssertEqual(stats.totalWorkouts, 0)
        XCTAssertEqual(stats.totalVolume, 0)
        XCTAssertEqual(stats.workoutsThisWeek, 0)
        XCTAssertEqual(stats.averageWorkoutDuration, 0)
    }

    // MARK: - Export

    func testCSVPreservesTheWorkoutWeightUnitFormatting() {
        let history = WorkoutHistory.inMemory([workout(
            exercise: TestData.dumbbellCurl,
            sets: [set(reps: 12, weight: 12.5, at: day(0))],
            at: day(0),
            unit: .kilograms
        )])

        let csv = history.export(.csv)

        XCTAssertTrue(csv.hasPrefix("Workout Name,Date,Exercise,Set,Set Type,Target Reps,Actual Reps,Weight,Target Duration,Actual Duration,Weight Unit,Completed\n"))
        XCTAssertTrue(csv.contains(",12.5,N/A,N/A,kg,Yes"))
    }

    func testCSVUsesCompletionStateNotTimestampOnly() {
        let planned = ExerciseSet(
            setNumber: 1,
            targetReps: 8,
            actualReps: nil,
            weight: 135,
            completedAt: day(0)
        )
        let history = WorkoutHistory.inMemory([workout(sets: [planned], at: day(0))])

        XCTAssertTrue(history.export(.csv).contains(",135,N/A,N/A,lbs,No"))
    }

    func testExportListsWorkoutsOldestFirst() {
        let history = WorkoutHistory.inMemory([workout("Newer", at: day(2)), workout("Older", at: day(1))])

        let csv = history.export(.csv)

        XCTAssertLessThan(
            try XCTUnwrap(csv.range(of: "\"Older\"")?.lowerBound),
            try XCTUnwrap(csv.range(of: "\"Newer\"")?.lowerBound)
        )
    }

    func testJSONDecodesBackToTheSavedWorkouts() throws {
        let saved = [workout("Older", at: day(1)), workout("Newer", at: day(2))]
        let history = WorkoutHistory.inMemory(saved)

        let json = history.export(.json)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([Workout].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.map(\.name), ["Older", "Newer"])
        XCTAssertTrue(json.contains("\n"), "pretty printed")
    }

    // MARK: - Storage seam

    func testReplacedHandlerRefreshesWorkoutsWithoutWriting() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        history.save(workout("Local", at: day(0)))
        let writesBefore = storage.writeCount

        storage.replaceStoredHistory(with: [workout("Restored B", at: day(2)), workout("Restored A", at: day(1))])

        XCTAssertEqual(names(history), ["Restored B", "Restored A"])
        XCTAssertEqual(storage.writeCount, writesBefore)
    }

    func testReplacedHandlerAfterClearingEmptiesHistory() {
        let storage = InMemoryWorkoutHistoryStorage()
        let history = WorkoutHistory(storage: storage)
        history.save(workout("Local", at: day(0)))

        storage.replaceStoredHistory(with: nil)

        XCTAssertTrue(history.workouts.isEmpty)
        XCTAssertTrue(history.isWritable)
    }

    private struct Undecodable: Error {}

    func testThrowingLoadLeavesStorageUntouchedAndRefusesWrites() {
        let existing = workout("Unreadable", at: day(0))
        let storage = InMemoryWorkoutHistoryStorage([existing])
        storage.loadError = Undecodable()

        let history = WorkoutHistory(storage: storage)
        history.save(workout("New", at: day(1)))
        history.save(contentsOf: [workout("Imported", at: day(2))])
        history.update(existing)
        history.delete(existing.id)

        XCTAssertTrue(history.workouts.isEmpty)
        XCTAssertFalse(history.isWritable)
        XCTAssertEqual(storage.writeCount, 0)
        XCTAssertEqual(storage.stored, [existing])
    }

    func testHistoryBecomesWritableAgainWhenAReplacementDecodes() {
        let storage = InMemoryWorkoutHistoryStorage([workout("Unreadable", at: day(0))])
        storage.loadError = Undecodable()
        let history = WorkoutHistory(storage: storage)

        storage.loadError = nil
        storage.replaceStoredHistory(with: [workout("Restored", at: day(1))])
        history.save(workout("New", at: day(2)))

        XCTAssertTrue(history.isWritable)
        XCTAssertEqual(names(history), ["New", "Restored"])
    }
}
