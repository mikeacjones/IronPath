import XCTest
@testable import IronPath

@MainActor
final class HistoricalWorkoutEditorViewModelTests: XCTestCase {

    private var store: DocumentStore!
    private var workoutDataManager: WorkoutDataManager!
    private var gymProfileManager: MockGymProfileManager!

    override func setUp() async throws {
        store = TestStores.makeStore()
        workoutDataManager = WorkoutDataManager(store: store)
        gymProfileManager = MockGymProfileManager()
    }

    override func tearDown() async throws {
        store = nil
        workoutDataManager = nil
        gymProfileManager = nil
    }

    // MARK: - Add Mode

    func testAddHistoricalWorkout_AtKilogramGym_SavesInKilograms() {
        let kgGym = GymProfile(
            name: "Metric Gym",
            availableEquipment: [.barbell, .dumbbells],
            preferredWeightUnit: .kilograms,
            defaultCableConfig: .defaultConfigForUnit(.kilograms)
        )
        gymProfileManager.addProfile(kgGym)

        let fixedDate = Date(timeIntervalSince1970: 1_735_000_000)
        let sut = HistoricalWorkoutEditorViewModel(
            gymProfileManager: gymProfileManager,
            workoutDataManager: workoutDataManager,
            now: fixedDate
        )

        XCTAssertEqual(sut.navigationTitle, "Add Workout")
        XCTAssertEqual(sut.weightUnit, .kilograms)
        XCTAssertFalse(sut.canSave)

        sut.workoutName = "Metric Push Day"
        sut.workoutDate = fixedDate
        sut.workoutDuration = 2700
        sut.notes = "Solid top set"
        sut.isDeload = true

        let benchExercise = WorkoutExercise(
            exercise: TestData.benchPress,
            sets: [
                ExerciseSet(setNumber: 1, targetReps: 8, actualReps: nil, weight: 80, restPeriod: 90),
                ExerciseSet(setNumber: 2, targetReps: 8, actualReps: 8, weight: 82.5, restPeriod: 90)
            ],
            orderIndex: 0
        )
        sut.editorViewModel.addExercise(benchExercise)
        XCTAssertTrue(sut.canSave)

        let saved = sut.save()

        XCTAssertEqual(saved.weightUnit, .kilograms)
        XCTAssertEqual(saved.name, "Metric Push Day")
        XCTAssertEqual(saved.notes, "Solid top set")
        XCTAssertTrue(saved.isDeload)
        XCTAssertEqual(saved.completedAt, fixedDate)
        XCTAssertEqual(saved.startedAt, fixedDate.addingTimeInterval(-2700))
        XCTAssertEqual(saved.exercises.count, 1)
        XCTAssertTrue(saved.exercises[0].sets.allSatisfy(\.isCompleted))
        XCTAssertEqual(saved.exercises[0].sets[0].actualReps, 8)
        XCTAssertEqual(saved.exercises[0].sets[1].weight, 82.5)

        // Verify persistence through a fresh manager backed by the same DocumentStore.
        let reloaded = WorkoutDataManager(store: store).getWorkout(byId: saved.id)
        XCTAssertEqual(reloaded?.weightUnit, .kilograms)
        XCTAssertEqual(reloaded?.name, "Metric Push Day")
        XCTAssertEqual(reloaded?.exercises.first?.sets.map(\.weight), [80, 82.5])
    }

    func testAddHistoricalWorkout_AtPoundsGym_SavesInPounds() {
        let lbsGym = GymProfile(
            name: "Imperial Gym",
            availableEquipment: [.barbell],
            preferredWeightUnit: .pounds,
            defaultCableConfig: .defaultConfig
        )
        gymProfileManager.addProfile(lbsGym)

        let sut = HistoricalWorkoutEditorViewModel(
            gymProfileManager: gymProfileManager,
            workoutDataManager: workoutDataManager
        )
        sut.workoutName = "Imperial Squat"
        sut.editorViewModel.addExerciseFromLibrary(TestData.squat)

        let saved = sut.save()

        XCTAssertEqual(saved.weightUnit, .pounds)
        XCTAssertEqual(workoutDataManager.getWorkout(byId: saved.id)?.weightUnit, .pounds)
    }

    // MARK: - Edit Mode

    func testEditHistoricalWorkout_PreservesOriginalUnitAndAppliesChanges() {
        // Active gym is now in kilograms, while the saved workout was recorded in pounds.
        let kgGym = GymProfile(
            name: "Metric Gym",
            availableEquipment: [.barbell, .dumbbells],
            preferredWeightUnit: .kilograms,
            defaultCableConfig: .defaultConfigForUnit(.kilograms)
        )
        gymProfileManager.addProfile(kgGym)

        let createdAt = Date(timeIntervalSince1970: 1_730_000_000)
        let originalCompletedAt = Date(timeIntervalSince1970: 1_730_003_600)
        let sessionRef = ProgramSessionRef(planID: UUID(), mesocycle: 1, week: 2, day: 1)
        let originalWorkout = Workout(
            name: "Original Push",
            exercises: [
                WorkoutExercise(
                    exercise: TestData.benchPress,
                    sets: [
                        ExerciseSet(
                            setNumber: 1,
                            targetReps: 10,
                            actualReps: 10,
                            weight: 185,
                            restPeriod: 90,
                            completedAt: originalCompletedAt
                        )
                    ],
                    orderIndex: 0
                )
            ],
            createdAt: createdAt,
            startedAt: originalCompletedAt.addingTimeInterval(-3600),
            completedAt: originalCompletedAt,
            notes: "Initial notes",
            isDeload: false,
            estimatedCalories: 420,
            weightUnit: .pounds,
            programSession: sessionRef
        )
        workoutDataManager.saveWorkout(originalWorkout)

        let sut = HistoricalWorkoutEditorViewModel(
            editing: originalWorkout,
            gymProfileManager: gymProfileManager,
            workoutDataManager: workoutDataManager
        )

        XCTAssertEqual(sut.navigationTitle, "Edit Workout")
        XCTAssertEqual(sut.weightUnit, .pounds)
        XCTAssertEqual(sut.workoutName, "Original Push")
        XCTAssertEqual(sut.notes, "Initial notes")
        XCTAssertFalse(sut.isDeload)
        XCTAssertNil(sut.customDurationOption)

        let editedDate = Date(timeIntervalSince1970: 1_730_090_000)
        sut.workoutName = "Edited Push"
        sut.workoutDate = editedDate
        sut.workoutDuration = 5400
        sut.notes = "Updated notes"
        sut.isDeload = true
        sut.editorViewModel.addExerciseFromLibrary(TestData.dumbbellCurl)

        let updated = sut.save()

        XCTAssertEqual(updated.id, originalWorkout.id)
        XCTAssertEqual(updated.createdAt, createdAt)
        XCTAssertEqual(updated.weightUnit, .pounds)
        XCTAssertEqual(updated.estimatedCalories, 420)
        XCTAssertEqual(updated.programSession, sessionRef)
        XCTAssertEqual(updated.name, "Edited Push")
        XCTAssertEqual(updated.notes, "Updated notes")
        XCTAssertTrue(updated.isDeload)
        XCTAssertEqual(updated.completedAt, editedDate)
        XCTAssertEqual(updated.startedAt, editedDate.addingTimeInterval(-5400))
        XCTAssertEqual(updated.exercises.count, 2)
        XCTAssertTrue(updated.exercises.flatMap(\.sets).allSatisfy(\.isCompleted))

        let allWorkouts = WorkoutDataManager(store: store).getWorkoutHistory()
        XCTAssertEqual(allWorkouts.count, 1)
        XCTAssertEqual(allWorkouts.first?.id, originalWorkout.id)
        XCTAssertEqual(allWorkouts.first?.weightUnit, .pounds)
        XCTAssertEqual(allWorkouts.first?.name, "Edited Push")
        XCTAssertEqual(allWorkouts.first?.notes, "Updated notes")
        XCTAssertEqual(allWorkouts.first?.isDeload, true)
    }

    func testEditHistoricalWorkout_PreservesKilogramsWhenActiveGymUsesPounds() {
        let lbsGym = GymProfile(
            name: "Home Gym",
            availableEquipment: [.barbell],
            preferredWeightUnit: .pounds,
            defaultCableConfig: .defaultConfig
        )
        gymProfileManager.addProfile(lbsGym)

        let kgWorkout = TestData.loggedWorkout(
            name: "Travel Kg Session",
            exercise: TestData.benchPress,
            reps: [8, 8],
            weight: 90,
            daysAgo: 2,
            unit: .kilograms
        )
        workoutDataManager.saveWorkout(kgWorkout)

        let sut = HistoricalWorkoutEditorViewModel(
            editing: kgWorkout,
            gymProfileManager: gymProfileManager,
            workoutDataManager: workoutDataManager
        )

        XCTAssertEqual(sut.weightUnit, .kilograms)
        sut.workoutName = "Travel Kg Session (Updated)"
        let updated = sut.save()

        XCTAssertEqual(updated.weightUnit, .kilograms)
        XCTAssertEqual(WorkoutDataManager(store: store).getWorkout(byId: kgWorkout.id)?.weightUnit, .kilograms)
        XCTAssertEqual(WorkoutDataManager(store: store).getWorkout(byId: kgWorkout.id)?.name, "Travel Kg Session (Updated)")
    }

    func testEditHistoricalWorkout_ExposesNonPresetDurationAsCustomOption() {
        let completedAt = Date(timeIntervalSince1970: 1_730_000_000)
        let workout = Workout(
            name: "Quick Session",
            exercises: [TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0)],
            createdAt: completedAt,
            startedAt: completedAt.addingTimeInterval(-2520), // 42 min
            completedAt: completedAt,
            weightUnit: .kilograms
        )

        let sut = HistoricalWorkoutEditorViewModel(
            editing: workout,
            gymProfileManager: gymProfileManager,
            workoutDataManager: workoutDataManager
        )

        XCTAssertEqual(sut.workoutDuration, 2520)
        XCTAssertEqual(sut.customDurationOption, 2520)
    }
}
