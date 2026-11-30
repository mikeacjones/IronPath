import XCTest
@testable import IronPath

final class VolumeAndEffortTests: XCTestCase {

    func testLandmarksAreOrdered() {
        for muscle in MuscleGroup.allCases {
            let l = VolumeLandmarks.forMuscle(muscle)
            XCTAssertLessThanOrEqual(l.mv, l.mev, "\(muscle)")
            XCTAssertLessThanOrEqual(l.mev, l.mavLow, "\(muscle)")
            XCTAssertLessThanOrEqual(l.mavLow, l.mavHigh, "\(muscle)")
            XCTAssertLessThanOrEqual(l.mavHigh, l.mrv, "\(muscle)")
        }
    }

    func testStartAndPeakStayWithinMRVAndRise() {
        for muscle in MuscleGroup.programmable {
            let l = VolumeLandmarks.forMuscle(muscle)
            for level in FitnessLevel.allCases {
                let start = l.startingSets(for: level)
                let peak = l.peakSets(for: level)
                XCTAssertGreaterThanOrEqual(start, 2, "\(muscle) \(level)")
                XCTAssertGreaterThanOrEqual(peak, start, "\(muscle) \(level)")
                XCTAssertLessThanOrEqual(peak, l.mrv, "\(muscle) \(level)")
            }
        }
    }

    func testAdvancedLiftersGetMoreVolumeThanBeginners() {
        let chest = VolumeLandmarks.forMuscle(.chest)
        XCTAssertLessThan(chest.peakSets(for: .beginner), chest.peakSets(for: .advanced))
        XCTAssertLessThan(chest.startingSets(for: .beginner), chest.startingSets(for: .advanced))
    }

    func testRIRDescendsFromThreeToZero() {
        let schedule = (0..<4).map { EffortSchedule.targetRIR(week: $0, accumulationWeeks: 4, experience: .intermediate) }
        XCTAssertEqual(schedule, [3, 2, 1, 0])
    }

    func testBeginnersNeverTrainToFailure() {
        let schedule = (0..<5).map { EffortSchedule.targetRIR(week: $0, accumulationWeeks: 5, experience: .beginner) }
        XCTAssertEqual(schedule.first, 3)
        XCTAssertEqual(schedule.min(), 1)
        XCTAssertEqual(schedule, schedule.sorted(by: >))
    }

    func testVolumeCounterCountsSecondaryAsHalf() {
        let workout = TestData.loggedWorkout(exercise: TestData.benchPress, reps: [8, 8, 8], weight: 135, daysAgo: 0)
        let totals = VolumeCounter.weeklySets(in: [workout])
        XCTAssertEqual(totals[.chest], 3)
        XCTAssertEqual(totals[.triceps], 1.5)
    }

    func testSplitTemplatesCoverEveryDayCount() {
        for split in WorkoutSplit.allCases {
            for days in 2...6 {
                let sessions = SplitTemplates.sessions(for: split, daysPerWeek: days)
                XCTAssertEqual(sessions.count, days, "\(split) \(days)")
                XCTAssertTrue(sessions.allSatisfy { !$0.muscles.isEmpty }, "\(split) \(days)")
            }
        }
    }

    func testRepSchemesMatchStyle() {
        let heavy = RepScheme.make(for: TestData.squat, style: .strength, isFirstCompoundOfSession: true, preferredRest: 90)
        XCTAssertEqual(heavy.range, 3...6)
        XCTAssertGreaterThanOrEqual(heavy.restSeconds, 180)

        let curl = RepScheme.make(for: TestData.dumbbellCurl, style: .hypertrophy, isFirstCompoundOfSession: false, preferredRest: 90)
        XCTAssertEqual(curl.range, 10...15)
        XCTAssertLessThanOrEqual(curl.restSeconds, 120)
    }
}
