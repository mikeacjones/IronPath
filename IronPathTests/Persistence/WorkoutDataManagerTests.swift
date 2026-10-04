import XCTest
@testable import IronPath

@MainActor
final class WorkoutDataManagerTests: XCTestCase {
    private var store: DocumentStore!
    private var sut: WorkoutDataManager!

    override func setUp() async throws {
        store = TestStores.makeStore()
        sut = WorkoutDataManager(store: store)
    }

    // MARK: - History

    func testHistoryIsChronologicalRegardlessOfSaveOrder() {
        let newer = TestData.loggedWorkout(name: "Newer", exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 1)
        let older = TestData.loggedWorkout(name: "Older", exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 5)

        sut.saveWorkout(newer)
        sut.saveWorkout(older)

        XCTAssertEqual(sut.getWorkoutHistory().map(\.name), ["Older", "Newer"])
    }

    func testHistoryHasNoCap() {
        let workouts = (0..<150).map { TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: Double($0)) }
        XCTAssertEqual(sut.saveWorkouts(workouts), 150)
        XCTAssertEqual(WorkoutDataManager(store: store).getWorkoutHistory().count, 150)
    }

    func testSaveIgnoresDuplicateID() {
        let workout = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 1)
        sut.saveWorkout(workout)
        sut.saveWorkout(workout)
        XCTAssertEqual(sut.getWorkoutHistory().count, 1)
    }

    func testUpdateAndDeletePersist() {
        var workout = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 1)
        sut.saveWorkout(workout)
        workout.name = "Renamed"
        sut.updateWorkout(workout)

        XCTAssertEqual(WorkoutDataManager(store: store).getWorkout(byId: workout.id)?.name, "Renamed")

        sut.deleteWorkout(byId: workout.id)
        XCTAssertNil(WorkoutDataManager(store: store).getWorkout(byId: workout.id))
    }

    func testLastWorkoutLookupIsCaseInsensitiveAndSkipsDeload() {
        sut.saveWorkout(TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 3))
        sut.saveWorkout(TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 95, daysAgo: 1, isDeload: true))

        let entry = sut.getLastWorkoutWith(exerciseName: "bench press", excludeDeload: true)
        XCTAssertEqual(entry?.sets.first?.weight, 135)
    }

    // MARK: - PRs

    func testDetectsPRAgainstEarlierWorkoutsWithUnitConversion() {
        sut.saveWorkout(TestData.loggedWorkout(exercise: TestData.benchPress, reps: [5], weight: 100, daysAgo: 7, unit: .kilograms))
        let current = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [5], weight: 225, daysAgo: 0, unit: .pounds)
        sut.saveWorkout(current)

        // 225 lb ≈ 102 kg, so this beats 100 kg.
        XCTAssertFalse(sut.detectWorkoutPRs(in: current).isEmpty)
    }

    func testNoPRWhenLighterThanBefore() {
        sut.saveWorkout(TestData.loggedWorkout(exercise: TestData.benchPress, reps: [5], weight: 100, daysAgo: 7, unit: .kilograms))
        let current = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [5], weight: 200, daysAgo: 0, unit: .pounds)
        sut.saveWorkout(current)

        XCTAssertTrue(sut.detectWorkoutPRs(in: current).isEmpty)
    }

    func testMoreRepsAtTopWeightIsARepPR() {
        sut.saveWorkout(TestData.loggedWorkout(exercise: TestData.benchPress, reps: [10, 10], weight: 135, daysAgo: 7))
        let current = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [11], weight: 135, daysAgo: 0)
        sut.saveWorkout(current)

        let prs = sut.detectWorkoutPRs(in: current)
        XCTAssertEqual(prs.map(\.type), [.reps])
        XCTAssertEqual(prs.first?.newValue, 11)
    }

    // MARK: - CSV

    func testCSVPreservesWorkoutWeightUnitFormatting() {
        let workout = Workout(
            name: "Kg Workout",
            exercises: [
                WorkoutExercise(
                    exercise: TestData.dumbbellCurl,
                    sets: [ExerciseSet(setNumber: 1, targetReps: 12, actualReps: 12, weight: 12.5, completedAt: Date(timeIntervalSince1970: 1_700_200_000))],
                    orderIndex: 0
                )
            ],
            completedAt: Date(timeIntervalSince1970: 1_700_200_000),
            weightUnit: .kilograms
        )
        sut.saveWorkout(workout)

        let csv = sut.exportHistoryAsCSV()
        XCTAssertTrue(csv.contains("Weight Unit,Completed"))
        XCTAssertTrue(csv.contains(",12.5,N/A,N/A,kg,Yes"))
    }

    func testCSVUsesCompletionStateNotTimestampOnly() {
        let workout = Workout(
            name: "Planned Edit",
            exercises: [
                WorkoutExercise(
                    exercise: TestData.benchPress,
                    sets: [ExerciseSet(setNumber: 1, targetReps: 8, actualReps: nil, weight: 135, completedAt: Date(timeIntervalSince1970: 1_700_200_000))],
                    orderIndex: 0
                )
            ],
            completedAt: Date(timeIntervalSince1970: 1_700_200_000),
            weightUnit: .pounds
        )
        sut.saveWorkout(workout)

        XCTAssertTrue(sut.exportHistoryAsCSV().contains(",135,N/A,N/A,lbs,No"))
    }

    func testCSVEscapesCommasAndQuotes() {
        var workout = TestData.loggedWorkout(name: "Push, \"Heavy\"", exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 0)
        workout.exercises[0].exercise.name = "Bench, Paused"
        sut.saveWorkout(workout)

        let csv = sut.exportHistoryAsCSV()
        XCTAssertTrue(csv.contains("\"Push, \"\"Heavy\"\"\""))
        XCTAssertTrue(csv.contains("\"Bench, Paused\""))
    }

    func testJSONExportRoundTrips() throws {
        sut.saveWorkout(TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8], weight: 135, daysAgo: 0))
        let data = try XCTUnwrap(sut.exportHistoryAsJSON())
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode([Workout].self, from: data).count, 1)
    }
}
