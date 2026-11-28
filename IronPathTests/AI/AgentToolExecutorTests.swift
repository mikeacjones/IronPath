import XCTest
@testable import IronPath

@MainActor
final class AgentToolExecutorTests: XCTestCase {
    private let historyKey = "workout_history"
    private let updatedKey = "workout_history_updated"
    private let customExercisesKey = "customExercises"

    private var originalHistoryData: Data?
    private var originalUpdatedAt: Any?
    private var originalCustomExercisesData: Data?
    private var originalCustomExercises: [Exercise] = []

    override func setUp() {
        super.setUp()
        originalHistoryData = UserDefaults.standard.data(forKey: historyKey)
        originalUpdatedAt = UserDefaults.standard.object(forKey: updatedKey)
        originalCustomExercisesData = UserDefaults.standard.data(forKey: customExercisesKey)
        originalCustomExercises = CustomExerciseStore.shared.exercises
    }

    override func tearDown() {
        if let originalHistoryData {
            UserDefaults.standard.set(originalHistoryData, forKey: historyKey)
        } else {
            UserDefaults.standard.removeObject(forKey: historyKey)
        }

        if let originalUpdatedAt {
            UserDefaults.standard.set(originalUpdatedAt, forKey: updatedKey)
        } else {
            UserDefaults.standard.removeObject(forKey: updatedKey)
        }

        CustomExerciseStore.shared.exercises = originalCustomExercises
        if let originalCustomExercisesData {
            UserDefaults.standard.set(originalCustomExercisesData, forKey: customExercisesKey)
        } else {
            UserDefaults.standard.removeObject(forKey: customExercisesKey)
        }

        super.tearDown()
    }

    func testWorkoutHistoryToolReturnsMostRecentWorkoutsFirstAndCountsSinceLastDeload() async throws {
        let olderDeload = makeWorkout(
            name: "Older Deload",
            completedAt: Date(timeIntervalSince1970: 1_700_000_000),
            isDeload: true
        )
        let middle = makeWorkout(
            name: "Middle Workout",
            completedAt: Date(timeIntervalSince1970: 1_700_100_000)
        )
        let newest = makeWorkout(
            name: "Newest Workout",
            completedAt: Date(timeIntervalSince1970: 1_700_200_000)
        )
        CloudSyncManager.shared.saveWorkoutHistory([olderDeload, middle, newest])

        let result = try await makeExecutor().execute(ToolCall(
            id: "history",
            name: "get_workout_history",
            input: ["limit": 2]
        ))

        let workouts = try XCTUnwrap(result.content["workouts"] as? [[String: Any]])
        XCTAssertEqual(workouts.first?["name"] as? String, "Newest Workout")
        XCTAssertEqual(workouts.last?["name"] as? String, "Middle Workout")
        XCTAssertEqual(result.content["workoutsSinceDeload"] as? Int, 2)
    }

    func testExerciseHistoryToolUsesMostRecentSessions() async throws {
        let oldWorkout = makeWorkout(
            name: "Old Bench",
            completedAt: Date(timeIntervalSince1970: 1_700_000_000),
            exercise: TestData.benchPress,
            weight: 135
        )
        let newWorkout = makeWorkout(
            name: "New Bench",
            completedAt: Date(timeIntervalSince1970: 1_700_200_000),
            exercise: TestData.benchPress,
            weight: 185
        )
        CloudSyncManager.shared.saveWorkoutHistory([oldWorkout, newWorkout])

        let result = try await makeExecutor().execute(ToolCall(
            id: "exercise_history",
            name: "get_exercise_history",
            input: ["exercise_name": TestData.benchPress.name]
        ))

        let sessions = try XCTUnwrap(result.content["sessions"] as? [[String: Any]])
        let firstSets = try XCTUnwrap(sessions.first?["sets"] as? [[String: Any]])
        XCTAssertEqual(firstSets.first?["weight"] as? Double, 185)
    }

    func testAddExerciseUsesPersistedCustomExerciseMetadata() async throws {
        let name = "Agent Cable Row \(UUID().uuidString)"
        let customExercise = Exercise(
            name: name,
            primaryMuscleGroups: [.back],
            equipment: .cables,
            isCustom: true
        )
        CustomExerciseStore.shared.addExerciseUnchecked(customExercise)

        let builder = makeBuilder()
        let executor = AgentToolExecutor(builder: builder, weightUnit: .pounds)
        _ = try await executor.execute(ToolCall(
            id: "add",
            name: "add_exercise",
            input: [
                "name": name,
                "sets": 3,
                "reps": "10",
                "weight": 80.0,
                "rest_seconds": 90
            ]
        ))

        XCTAssertEqual(builder.exercises.first?.exercise.equipment, .cables)
        XCTAssertEqual(builder.exercises.first?.exercise.primaryMuscleGroups, Set([.back]))
    }

    private func makeExecutor() -> AgentToolExecutor {
        AgentToolExecutor(builder: makeBuilder(), weightUnit: .pounds)
    }

    private func makeBuilder() -> AgentWorkoutBuilder {
        AgentWorkoutBuilder(
            workoutType: nil,
            targetMuscleGroups: nil,
            userNotes: nil,
            techniqueOptions: WorkoutGenerationOptions(),
            profile: TestData.sampleUserProfile,
            gymProfile: .defaultProfile
        )
    }

    private func makeWorkout(
        name: String,
        completedAt: Date,
        exercise: Exercise = TestData.squat,
        weight: Double = 225,
        isDeload: Bool = false
    ) -> Workout {
        Workout(
            name: name,
            exercises: [
                WorkoutExercise(
                    exercise: exercise,
                    sets: [
                        ExerciseSet(
                            setNumber: 1,
                            targetReps: 5,
                            actualReps: 5,
                            weight: weight,
                            completedAt: completedAt
                        )
                    ],
                    orderIndex: 0
                )
            ],
            completedAt: completedAt,
            isDeload: isDeload,
            weightUnit: .pounds
        )
    }
}
