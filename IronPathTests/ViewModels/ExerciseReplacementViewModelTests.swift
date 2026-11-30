import XCTest
import SwiftUI
@testable import IronPath

@MainActor
final class ExerciseReplacementViewModelTests: XCTestCase {

    var sut: ExerciseReplacementViewModel!
    var mockSimilarityService: MockExerciseSimilarityService!
    var mockGymProfileManager: MockGymProfileManager!
    var preferences: [String: ExerciseSuggestionPreference] = [:]
    var loadSuggestions: [String: LoadPrescription] = [:]

    override func setUp() async throws {
        mockSimilarityService = MockExerciseSimilarityService()
        mockGymProfileManager = MockGymProfileManager()
        mockGymProfileManager.addProfile(TestData.sampleGymProfile)
        preferences = [:]
        loadSuggestions = [:]

        sut = ExerciseReplacementViewModel(
            similarityService: mockSimilarityService,
            gymProfileManager: mockGymProfileManager,
            preferenceProvider: { [unowned self] in self.preferences[$0] ?? .normal },
            loadSuggestion: { [unowned self] in self.loadSuggestions[$0.name] },
            exerciseCountProvider: { 100 }
        )
    }

    override func tearDown() async throws {
        sut = nil
        mockSimilarityService = nil
        mockGymProfileManager = nil
    }

    // MARK: - Initialization

    func testInit_StartsWithNoExerciseToReplace() {
        XCTAssertNil(sut.exerciseToReplace)
    }

    func testTotalExerciseCount_ReturnsProviderValue() {
        XCTAssertEqual(sut.totalExerciseCount, 100)
    }

    // MARK: - Initiate / Cancel

    func testInitiateReplacement_SetsExerciseToReplace() {
        let exercise = TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0)
        sut.initiateReplacement(for: exercise)
        XCTAssertEqual(sut.exerciseToReplace?.id, exercise.id)
    }

    func testInitiateReplacement_ClearsSearchText() {
        sut.searchText = "Previous"
        sut.initiateReplacement(for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0))
        XCTAssertEqual(sut.searchText, "")
    }

    func testInitiateReplacement_LoadsSimilaritySuggestions() {
        mockSimilarityService.suggestionsToReturn = [(TestData.squat, 0.8), (TestData.latPulldown, 0.6)]
        sut.initiateReplacement(for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0))
        XCTAssertEqual(sut.similaritySuggestions.count, 2)
    }

    func testSuggestions_ExcludeBlockedExercises() {
        preferences[TestData.squat.name] = .doNotSuggest
        mockSimilarityService.suggestionsToReturn = [(TestData.squat, 0.9), (TestData.latPulldown, 0.6)]
        sut.initiateReplacement(for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0))
        XCTAssertEqual(sut.similaritySuggestions.map(\.0.name), [TestData.latPulldown.name])
    }

    func testSuggestions_PreferenceNudgesOrder() {
        preferences[TestData.latPulldown.name] = .preferMore
        preferences[TestData.squat.name] = .preferLess
        mockSimilarityService.suggestionsToReturn = [(TestData.squat, 0.75), (TestData.latPulldown, 0.7)]
        sut.initiateReplacement(for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0))
        XCTAssertEqual(sut.similaritySuggestions.first?.0.name, TestData.latPulldown.name)
    }

    func testCancelReplacement_ClearsState() {
        mockSimilarityService.suggestionsToReturn = [(TestData.squat, 0.8)]
        sut.initiateReplacement(for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0))
        sut.cancelReplacement()
        XCTAssertNil(sut.exerciseToReplace)
        XCTAssertTrue(sut.similaritySuggestions.isEmpty)
    }

    // MARK: - Quick Replace

    func testQuickReplace_CallsOnReplacementCallback() {
        var replacedOld: WorkoutExercise?
        var replacedNew: WorkoutExercise?
        sut.onReplacement = { old, new in
            replacedOld = old
            replacedNew = new
        }
        let original = TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0)
        sut.exerciseToReplace = original

        sut.quickReplace(with: TestData.squat)

        XCTAssertEqual(replacedOld?.id, original.id)
        XCTAssertEqual(replacedNew?.exercise.name, TestData.squat.name)
    }

    func testQuickReplace_KeepsWorkingSetCountAndDropsOldLoad() {
        var replacement: WorkoutExercise?
        sut.onReplacement = { _, new in replacement = new }
        sut.exerciseToReplace = TestData.workoutExercise(
            exercise: TestData.benchPress,
            orderIndex: 0,
            sets: [
                TestData.standardSet(number: 1, targetReps: 8, weight: 135),
                TestData.standardSet(number: 2, targetReps: 8, weight: 135),
                TestData.standardSet(number: 3, targetReps: 8, weight: 135)
            ]
        )

        sut.quickReplace(with: TestData.squat)

        XCTAssertEqual(replacement?.sets.count, 3)
        XCTAssertEqual(replacement?.sets[0].targetReps, 8)
        XCTAssertNil(replacement?.sets[0].weight, "Bench load must not carry over to squat")
    }

    func testQuickReplace_UsesNewExerciseSuggestion() {
        loadSuggestions[TestData.squat.name] = LoadPrescription(weight: 225, reps: 6, note: "Add a rep")
        var replacement: WorkoutExercise?
        sut.onReplacement = { _, new in replacement = new }
        sut.exerciseToReplace = TestData.workoutExercise(
            exercise: TestData.benchPress,
            orderIndex: 0,
            sets: [TestData.standardSet(number: 1, targetReps: 8, weight: 135)]
        )

        sut.quickReplace(with: TestData.squat)

        XCTAssertEqual(replacement?.sets.first?.weight, 225)
        XCTAssertEqual(replacement?.sets.first?.targetReps, 6)
    }

    func testQuickReplace_PreservesOrderIndex() {
        var replacement: WorkoutExercise?
        sut.onReplacement = { _, new in replacement = new }
        sut.exerciseToReplace = TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 5)

        sut.quickReplace(with: TestData.squat)

        XCTAssertEqual(replacement?.orderIndex, 5)
    }

    func testQuickReplace_ClearsState() {
        sut.exerciseToReplace = TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0)
        mockSimilarityService.suggestionsToReturn = [(TestData.squat, 0.8)]
        sut.loadSimilaritySuggestions()

        sut.quickReplace(with: TestData.squat)

        XCTAssertNil(sut.exerciseToReplace)
        XCTAssertTrue(sut.similaritySuggestions.isEmpty)
    }

    // MARK: - Helpers

    func testTopSuggestions_CapsAtEight() {
        mockSimilarityService.suggestionsToReturn = (0..<10).map { (TestData.benchPress, Double($0) / 10) }
        sut.initiateReplacement(for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0))
        XCTAssertEqual(sut.topSuggestions.count, 8)
    }

    func testSimilarityColor() {
        XCTAssertEqual(sut.similarityColor(for: 0.85), .green)
        XCTAssertEqual(sut.similarityColor(for: 0.7), .blue)
        XCTAssertEqual(sut.similarityColor(for: 0.5), .orange)
        XCTAssertEqual(sut.similarityColor(for: 0.3), .gray)
    }
}
