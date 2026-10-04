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

    func testCSVTokenizerHandlesQuotesLineBreaksAndCRLF() {
        let text = "a,b,c\r\n\"x, y\",\"say \"\"hi\"\"\",\"line1\nline2\"\r\n\r\n1,2,3"
        XCTAssertEqual(FitBodCSVImporter.parseCSV(text), [
            ["a", "b", "c"],
            ["x, y", "say \"hi\"", "line1\nline2"],
            ["1", "2", "3"]
        ])
    }

    func testFitBodParserKeepsFileOrderAndAcceptsDecimalCommas() async throws {
        let csv = """
        Date,Exercise,Reps,Weight(kg),isWarmup,Note,Multiplier
        2025-05-03 12:00:00 +0000,Squat,5,"102,5",false,"Felt good, deep",1
        2025-05-03 12:00:00 +0000,Bench Press,8,80,false,,1
        2025-05-03 12:00:00 +0000,Squat,5,"102,5",false,,1
        2025-05-03 12:00:00 +0000,Barbell Row,10,60,false,,1
        2025-05-03 12:00:00 +0000,Plank,,,false,,1
        """

        let workouts = try await FitBodCSVImporter().parse(csv)
        let workout = try XCTUnwrap(workouts.first)

        XCTAssertEqual(workout.exercises.map(\.name), ["Squat", "Bench Press", "Barbell Row"])
        XCTAssertEqual(workout.exercises.first?.sets.map(\.weight), [102.5, 102.5])
        XCTAssertEqual(workout.exercises.first?.sets.first?.note, "Felt good, deep")
    }

    func testReimportingTheSameWorkoutsSkipsDuplicates() async throws {
        let dataManager = MockWorkoutDataManager()
        let importManager = ImportManager(workoutDataManager: dataManager)
        let parsed = ParsedWorkout(
            date: Date(timeIntervalSince1970: 1_700_000_000),
            name: "Imported Workout",
            exercises: [ParsedExercise(name: "Bench Press", sets: [ParsedSet(reps: 8, weight: 135)], matchedExercise: TestData.benchPress)]
        )
        let session = ImportSession()
        session.parsedWorkouts = [parsed]
        session.selectedWorkouts = [parsed.id]
        session.sourceUnit = .pounds

        let first = try await importManager.importWorkouts(session)
        let second = try await importManager.importWorkouts(session)

        XCTAssertEqual(first.successCount, 1)
        XCTAssertEqual(second.successCount, 0)
        XCTAssertEqual(second.duplicateCount, 1)
        XCTAssertEqual(dataManager.savedWorkouts.count, 1)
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
