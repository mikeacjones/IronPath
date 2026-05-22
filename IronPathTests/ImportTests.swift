import XCTest
@testable import IronPath

@MainActor
final class ImportTests: XCTestCase {
    func testFitBodParserGroupsRowsByUTCSourceDay() async throws {
        let csv = """
        Date,Exercise,Reps,Weight(lbs),isWarmup,Note,Multiplier
        2025-05-03 00:30:00 +0000,Bench Press,8,135,false,,1
        2025-05-03 23:30:00 +0000,Bench Press,8,135,false,,1
        """

        let workouts = try await FitBodCSVImporter().parse(csv)

        XCTAssertEqual(workouts.count, 1)
        XCTAssertEqual(workouts.first?.name, "Workout - May 3, 2025")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let day = try XCTUnwrap(workouts.first?.date)
        XCTAssertEqual(calendar.component(.day, from: day), 3)
        XCTAssertEqual(calendar.component(.hour, from: day), 12)
    }

    func testFitBodParserPreservesSetMultiplier() async throws {
        let csv = """
        Date,Exercise,Reps,Weight(lbs),isWarmup,Note,Multiplier
        2025-05-03 12:00:00 +0000,Dumbbell Curl,10,25,false,,2
        """

        let workouts = try await FitBodCSVImporter().parse(csv)

        XCTAssertEqual(workouts.first?.exercises.first?.sets.first?.multiplier, 2)
    }

    func testImportManagerAppliesParsedMultiplierToWorkoutExercise() async throws {
        let mockWorkoutDataManager = MockWorkoutDataManager()
        let importManager = ImportManager(workoutDataManager: mockWorkoutDataManager)
        let parsedWorkout = ParsedWorkout(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            name: "Imported Workout",
            exercises: [
                ParsedExercise(
                    name: "Dumbbell Curl",
                    sets: [
                        ParsedSet(reps: 10, weight: 25, multiplier: 2)
                    ],
                    matchedExercise: TestData.dumbbellCurl
                )
            ]
        )

        let session = ImportSession()
        session.parsedWorkouts = [parsedWorkout]
        session.selectedWorkouts = [parsedWorkout.id]
        session.sourceUnit = .pounds

        let result = try await importManager.importWorkouts(session)

        XCTAssertEqual(result.successCount, 1)
        XCTAssertEqual(mockWorkoutDataManager.savedWorkouts.first?.exercises.first?.exercise.multiplier, 2)
    }
}
