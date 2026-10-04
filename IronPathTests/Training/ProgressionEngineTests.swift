import XCTest
@testable import IronPath

@MainActor
final class ProgressionEngineTests: XCTestCase {
    private let engine = ProgressionEngine(rounding: StepRounding(step: 5))
    private let scheme = RepScheme(lower: 8, upper: 12, restSeconds: 120)

    private func exposure(_ reps: [Int], weight: Double, isDeload: Bool = false, daysAgo: Double = 1, unit: WeightUnit = .pounds) -> ExerciseExposure {
        let workout = TestData.loggedWorkout(exercise: TestData.benchPress, reps: reps, weight: weight, daysAgo: daysAgo, unit: unit, isDeload: isDeload)
        return ExerciseExposure(exercise: workout.exercises[0], unit: unit, date: workout.historyDate, isDeload: isDeload, programSession: nil)
    }

    func testNoHistoryLeavesWeightBlank() {
        let result = engine.prescribe(exercise: TestData.benchPress, scheme: scheme, history: [], unit: .pounds)
        XCTAssertNil(result.weight)
        XCTAssertTrue(scheme.range.contains(result.reps))
    }

    func testFirstTimeBodyweightNoteDoesNotAskForAWeight() throws {
        let pushUps = try XCTUnwrap(ExerciseDatabase.shared.exercises.first { $0.name == "Push-Ups" })
        let result = engine.prescribe(exercise: pushUps, scheme: scheme, history: [], unit: .pounds)
        XCTAssertNil(result.weight)
        XCTAssertFalse(result.note.contains("pick a weight"), result.note)
    }

    func testWithinRangeAddsARepAtSameLoad() {
        let result = engine.prescribe(exercise: TestData.benchPress, scheme: scheme, history: [exposure([10, 9, 9], weight: 135)], unit: .pounds)
        XCTAssertEqual(result.weight, 135)
        XCTAssertEqual(result.reps, 10)
    }

    func testTopOfRangeOnEverySetIncreasesLoadAndResetsReps() {
        let result = engine.prescribe(exercise: TestData.benchPress, scheme: scheme, history: [exposure([12, 12, 12], weight: 135)], unit: .pounds)
        XCTAssertEqual(result.weight, 140)
        XCTAssertEqual(result.reps, 8)
    }

    func testTopOfRangeOnSomeSetsDoesNotIncrease() {
        let result = engine.prescribe(exercise: TestData.benchPress, scheme: scheme, history: [exposure([12, 12, 10], weight: 135)], unit: .pounds)
        XCTAssertEqual(result.weight, 135)
        XCTAssertEqual(result.reps, 11)
    }

    func testBelowRangeReducesLoad() {
        let result = engine.prescribe(exercise: TestData.benchPress, scheme: scheme, history: [exposure([6, 5, 5], weight: 135)], unit: .pounds)
        XCTAssertEqual(result.weight, 120)
        XCTAssertEqual(result.reps, 8)
    }

    func testDeloadExposuresAreIgnored() {
        let history = [exposure([8, 8], weight: 65, isDeload: true, daysAgo: 1), exposure([12, 12, 12], weight: 135, daysAgo: 8)]
        let result = engine.prescribe(exercise: TestData.benchPress, scheme: scheme, history: history, unit: .pounds)
        XCTAssertEqual(result.weight, 140)
    }

    func testHistoryInOtherUnitIsConverted() throws {
        let result = engine.prescribe(exercise: TestData.benchPress, scheme: scheme, history: [exposure([10, 10], weight: 100, unit: .kilograms)], unit: .pounds)
        let weight = try XCTUnwrap(result.weight)
        XCTAssertEqual(weight, 220, accuracy: 0.01)
    }

    func testDeloadUsesWeekOneLoadThenHalf() {
        let early = engine.deloadPrescription(exercise: TestData.benchPress, scheme: scheme, history: [], unit: .pounds, firstWeekLoad: 135, lateInWeek: false)
        let late = engine.deloadPrescription(exercise: TestData.benchPress, scheme: scheme, history: [], unit: .pounds, firstWeekLoad: 135, lateInWeek: true)
        XCTAssertEqual(early.weight, 135)
        XCTAssertEqual(late.weight, 65)
    }

    // MARK: - Fatigue

    func testRegressionNeedsTwoExposuresAndAMeaningfulDrop() {
        XCTAssertFalse(FatigueMonitor.isRegressing([exposure([10], weight: 135)], unit: .pounds))
        XCTAssertFalse(FatigueMonitor.isRegressing([exposure([10], weight: 135, daysAgo: 1), exposure([10], weight: 135, daysAgo: 4)], unit: .pounds))
        XCTAssertTrue(FatigueMonitor.isRegressing([exposure([7], weight: 135, daysAgo: 1), exposure([10], weight: 135, daysAgo: 4)], unit: .pounds))
    }
}
