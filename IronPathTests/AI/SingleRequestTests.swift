import XCTest
@testable import IronPath

/// The five single-request operations of `WorkoutAI`, run against a scripted transport.
@MainActor
final class SingleRequestTests: XCTestCase {

    // MARK: - Helpers

    private func firstPrompt(_ request: ModelRequest) -> String {
        guard case .user(let text) = request.turns.first else { return "" }
        return text
    }

    private func replacementJSON(
        name: String = "Incline Dumbbell Press",
        sets: String = "3",
        reps: String = "\"8-10\"",
        weight: String = "50",
        rest: String = "90"
    ) -> String {
        """
        {"name": "\(name)", "sets": \(sets), "reps": \(reps), "weight": \(weight),
         "restSeconds": \(rest), "equipment": "dumbbells", "primaryMuscles": ["chest"], "notes": "n"}
        """
    }

    private func workout(minutes: Double, name: String = "Session") -> Workout {
        Workout(
            name: name,
            exercises: [TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0)],
            startedAt: Date().addingTimeInterval(-minutes * 60),
            completedAt: Date()
        )
    }

    private func equipmentCall(exercises: [JSONValue]) -> ModelToolCall {
        ModelToolCall(id: "t1", name: "generate_equipment_exercises", input: .object([
            "equipment_name": .string("Pec Deck"),
            "equipment_type": .string("specific_machine"),
            "exercises": .array(exercises)
        ]))
    }

    private func exerciseInput(name: String) -> JSONValue {
        .object([
            "name": .string(name),
            "primary_muscles": .array([.string("Chest")]),
            "difficulty": .string("Beginner"),
            "instructions": .string("Do it"),
            "form_tips": .string("Keep your back flat")
        ])
    }

    // MARK: - replacement(for:in:reason:)

    func testReplacementParsesReplyAndSendsOneRequest() async throws {
        let transport = ScriptedTransport([ScriptedTransport.text(replacementJSON())])
        let ai = WorkoutAI.scripted(transport)
        let original = TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 4)

        let result = try await ai.replacement(for: original, in: TestData.sampleWorkout, reason: "Sore shoulder")

        XCTAssertEqual(result.exercise.name, "Incline Dumbbell Press")
        XCTAssertEqual(result.orderIndex, 4)
        XCTAssertEqual(result.sets.count, 3)
        XCTAssertEqual(result.sets.first?.targetReps, 8)
        XCTAssertEqual(result.sets.first?.weight, 50)

        let requests = await transport.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(
            requests[0].system,
            "You are a fitness expert. Respond only with valid JSON - no markdown, no explanations."
        )
        XCTAssertTrue(requests[0].tools.isEmpty)
        XCTAssertEqual(requests[0].model, "test-model")
        XCTAssertTrue(firstPrompt(requests[0]).contains("Reason for replacement: Sore shoulder"))
        XCTAssertTrue(firstPrompt(requests[0]).contains("Find a replacement for the exercise \"Bench Press\"."))
    }

    func testReplacementOmitsReasonLineWhenReasonIsEmpty() async throws {
        let transport = ScriptedTransport([ScriptedTransport.text(replacementJSON())])
        let ai = WorkoutAI.scripted(transport)

        _ = try await ai.replacement(
            for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0),
            in: TestData.sampleWorkout
        )

        let requests = await transport.requests
        XCTAssertFalse(firstPrompt(requests[0]).contains("Reason for replacement"))
    }

    func testReplacementWithMalformedReplyThrowsUnusableReply() async {
        let transport = ScriptedTransport([ScriptedTransport.text("I would suggest lunges.")])
        let ai = WorkoutAI.scripted(transport)

        do {
            _ = try await ai.replacement(
                for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0),
                in: TestData.sampleWorkout
            )
            XCTFail("Expected an error")
        } catch let error as WorkoutAIError {
            guard case .unusableReply = error else { return XCTFail("Got \(error)") }
        } catch {
            XCTFail("Got \(error)")
        }
    }

    func testReplacementWithoutConnectionThrowsNotConfigured() async {
        let ai = WorkoutAI.scripted(ScriptedTransport([]), connected: false)

        do {
            _ = try await ai.replacement(
                for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0),
                in: TestData.sampleWorkout
            )
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .notConfigured)
        }
    }

    func testReplacementMapsTransportFailure() async {
        let ai = WorkoutAI.scripted(ScriptedTransport([.failure(.rateLimited(retryAfter: nil))]))

        do {
            _ = try await ai.replacement(
                for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0),
                in: TestData.sampleWorkout
            )
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .transport(.rateLimited(retryAfter: nil)))
        }
    }

    // MARK: - Untrusted model input

    func testReplacementClampsOddNumbersInsteadOfTrapping() async throws {
        let cases: [(sets: String, reps: String, weight: String, rest: String)] = [
            ("0", "\"\"", "-50", "-30"),
            ("-5", "\"-3\"", "1e308", "99999999999"),
            ("1000000000", "\"99999999\"", "\"abc\"", "\"x\""),
            ("99999999999999999999", "null", "null", "null"),
            ("\"many\"", "\"-\"", "0", "0")
        ]
        for odd in cases {
            let transport = ScriptedTransport([ScriptedTransport.text(
                replacementJSON(sets: odd.sets, reps: odd.reps, weight: odd.weight, rest: odd.rest)
            )])
            let ai = WorkoutAI.scripted(transport)

            let result = try await ai.replacement(
                for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0),
                in: TestData.sampleWorkout
            )

            XCTAssertTrue((1...20).contains(result.sets.count), "sets \(odd.sets) gave \(result.sets.count)")
            for set in result.sets {
                XCTAssertTrue((1...100).contains(set.targetReps), "reps \(odd.reps) gave \(set.targetReps)")
                XCTAssertTrue((0...3600).contains(set.restPeriod), "rest \(odd.rest) gave \(set.restPeriod)")
                if let weight = set.weight {
                    XCTAssertTrue(weight.isFinite && weight >= 0 && weight <= 10_000, "weight \(odd.weight) gave \(weight)")
                }
            }
        }
    }

    func testReplacementWithEmptyNameThrowsUnusableReply() async {
        let transport = ScriptedTransport([ScriptedTransport.text(replacementJSON(name: "   "))])
        let ai = WorkoutAI.scripted(transport)

        do {
            _ = try await ai.replacement(
                for: TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0),
                in: TestData.sampleWorkout
            )
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .unusableReply("The replacement had no exercise name"))
        }
    }

    func testReplyWithNoTextThrowsUnusableReply() async {
        let transport = ScriptedTransport([.reply(ModelReply(text: nil, toolCalls: [], stop: .endTurn))])
        let ai = WorkoutAI.scripted(transport)

        do {
            _ = try await ai.customExercise(describedAs: "a squat variation")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .unusableReply("The reply had no text"))
        }
    }

    // MARK: - customExercise(describedAs:)

    func testCustomExerciseParsesReply() async throws {
        let transport = ScriptedTransport([ScriptedTransport.text("""
            Here you go:
            {"name": "Tempo Goblet Squat", "primaryMuscles": ["quadriceps"], "secondaryMuscles": ["Glutes"],
             "equipment": "dumbbells", "difficulty": "beginner", "instructions": "Squat slowly",
             "formTips": "Chest up"}
            """)])
        let ai = WorkoutAI.scripted(transport)

        let exercise = try await ai.customExercise(describedAs: "slow goblet squat")

        XCTAssertEqual(exercise.name, "Tempo Goblet Squat")
        XCTAssertTrue(exercise.isCustom)
        XCTAssertEqual(exercise.difficulty, .beginner)
        XCTAssertEqual(exercise.primaryMuscleGroups, [.quads])
        XCTAssertEqual(exercise.secondaryMuscleGroups, [.glutes])
        XCTAssertEqual(exercise.instructions, "Squat slowly")

        let requests = await transport.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertTrue(firstPrompt(requests[0]).contains("Create a custom exercise based on this description: \"slow goblet squat\""))
        XCTAssertTrue(firstPrompt(requests[0]).contains("User's available equipment:"))
    }

    func testCustomExerciseWithMalformedReplyThrowsUnusableReply() async {
        let transport = ScriptedTransport([ScriptedTransport.text("{\"name\": \"Squat\"}")])
        let ai = WorkoutAI.scripted(transport)

        do {
            _ = try await ai.customExercise(describedAs: "squat")
            XCTFail("Expected an error")
        } catch {
            guard case .unusableReply = error as? WorkoutAIError else { return XCTFail("Got \(error)") }
        }
    }

    func testCustomExerciseWithEmptyNameThrowsUnusableReply() async {
        let transport = ScriptedTransport([ScriptedTransport.text("""
            {"name": "", "primaryMuscles": [], "secondaryMuscles": [], "equipment": "", "difficulty": "",
             "instructions": "", "formTips": ""}
            """)])
        let ai = WorkoutAI.scripted(transport)

        do {
            _ = try await ai.customExercise(describedAs: "x")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .unusableReply("The exercise had no name"))
        }
    }

    // MARK: - exercises(forEquipmentNamed:type:)

    func testEquipmentExercisesParsesToolCallAndRequiresTheTool() async throws {
        let transport = ScriptedTransport([ScriptedTransport.calls(
            equipmentCall(exercises: [exerciseInput(name: "Pec Fly"), exerciseInput(name: "Reverse Fly")])
        )])
        let ai = WorkoutAI.scripted(transport)

        let drafts = try await ai.exercises(forEquipmentNamed: "Pec Deck", type: .specificMachine)

        XCTAssertEqual(drafts.map(\.name), ["Pec Fly", "Reverse Fly"])
        XCTAssertEqual(drafts.first?.equipmentName, "Pec Deck")

        let requests = await transport.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].toolChoice, .required("generate_equipment_exercises"))
        XCTAssertEqual(requests[0].tools.map(\.name), ["generate_equipment_exercises"])
        XCTAssertEqual(requests[0].maxOutputTokens, 8192)
        XCTAssertTrue(firstPrompt(requests[0]).contains("Generate exercises for: Pec Deck"))
        XCTAssertTrue(firstPrompt(requests[0]).contains("This is a specific gym machine."))
    }

    func testEquipmentExercisesWithTextOnlyReplyThrowsUnusableReply() async {
        let transport = ScriptedTransport([ScriptedTransport.text("Try some flys.")])
        let ai = WorkoutAI.scripted(transport)

        do {
            _ = try await ai.exercises(forEquipmentNamed: "Pec Deck", type: .specificMachine)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .unusableReply("The reply had no tool call"))
        }
    }

    func testEquipmentExercisesWithOddToolInputThrowsInsteadOfTrapping() async {
        let oddInputs: [JSONValue] = [
            .null,
            .string(""),
            .object([:]),
            .object(["equipment_name": .string(""), "equipment_type": .int(-1), "exercises": .string("none")]),
            equipmentCall(exercises: []).input,
            equipmentCall(exercises: [.object(["name": .string("")]), .null, .int(Int.max)]).input
        ]
        for input in oddInputs {
            let transport = ScriptedTransport([ScriptedTransport.calls(
                ModelToolCall(id: "t", name: "generate_equipment_exercises", input: input)
            )])
            let ai = WorkoutAI.scripted(transport)

            do {
                _ = try await ai.exercises(forEquipmentNamed: "Pec Deck", type: .equipmentCategory)
                XCTFail("Expected an error for \(input)")
            } catch {
                guard case .unusableReply = error as? WorkoutAIError else { return XCTFail("Got \(error)") }
            }
        }
    }

    // MARK: - estimatedCalories(for:)

    func testCaloriesUsesTheModelsNumber() async {
        let transport = ScriptedTransport([ScriptedTransport.text("320")])
        let ai = WorkoutAI.scripted(transport)

        let calories = await ai.estimatedCalories(for: workout(minutes: 60))

        XCTAssertEqual(calories, 320)
        let requests = await transport.requests
        XCTAssertEqual(requests[0].system, "You are a fitness expert. Respond with only a number.")
        XCTAssertTrue(firstPrompt(requests[0]).hasPrefix("Estimate calories burned for this workout:"))
    }

    func testCaloriesFallsBackToFiveCaloriesPerMinuteWhenTheRequestFails() async {
        let ai = WorkoutAI.scripted(ScriptedTransport([.failure(.unreachable("offline"))]))

        let calories = await ai.estimatedCalories(for: workout(minutes: 60))

        XCTAssertEqual(calories, 300, accuracy: 5)
    }

    func testCaloriesFallsBackWhenTheReplyHasNoUsableNumber() async {
        // Found in the simulator: this reply used to give a flat 200.
        let ai = WorkoutAI.scripted(ScriptedTransport([
            ScriptedTransport.text("a lot!!! -99999999999999999999999 kcal")
        ]))

        let calories = await ai.estimatedCalories(for: workout(minutes: 60))

        XCTAssertEqual(calories, 300, accuracy: 5)
    }

    func testCaloriesFallsBackWhenNothingIsConfigured() async {
        let ai = WorkoutAI.scripted(ScriptedTransport([]), connected: false)

        let calories = await ai.estimatedCalories(for: workout(minutes: 40))

        XCTAssertEqual(calories, 200, accuracy: 5)
    }

    func testCaloriesFloorAppliesToFallbackAndToTheModelsNumber() async {
        let failing = WorkoutAI.scripted(ScriptedTransport([.failure(.timedOut)]))
        let shortRun = await failing.estimatedCalories(for: workout(minutes: 3))
        XCTAssertEqual(shortRun, 50)

        let modest = WorkoutAI.scripted(ScriptedTransport([ScriptedTransport.text("12")]))
        let lowEstimate = await modest.estimatedCalories(for: workout(minutes: 60))
        XCTAssertEqual(lowEstimate, 50)
    }

    func testCaloriesWithGarbageReplyNeverGoesBelowTheFloor() async {
        let replies = ["no idea", "-40", "0", "99999999999999999999999", "", "NaN"]
        for text in replies {
            let ai = WorkoutAI.scripted(ScriptedTransport([ScriptedTransport.text(text)]))
            let calories = await ai.estimatedCalories(for: workout(minutes: 30))
            XCTAssertGreaterThanOrEqual(calories, 50, "reply \(text)")
            XCTAssertLessThan(calories, 5000, "reply \(text)")
        }
    }

    func testFallbackCaloriesSurvivesAbsurdDurations() {
        var huge = workout(minutes: 1)
        huge.startedAt = Date(timeIntervalSince1970: 0)
        huge.completedAt = Date(timeIntervalSince1970: 1e15)
        XCTAssertGreaterThanOrEqual(WorkoutAI.fallbackCalories(for: huge), 50)

        var backwards = workout(minutes: 1)
        backwards.startedAt = Date()
        backwards.completedAt = Date().addingTimeInterval(-3600)
        XCTAssertEqual(WorkoutAI.fallbackCalories(for: backwards), 50)
    }

    // MARK: - summary(of:personalRecords:)

    func testSummaryReturnsTrimmedText() async {
        let transport = ScriptedTransport([ScriptedTransport.text("  Strong session.\n")])
        let ai = WorkoutAI.scripted(transport)

        let summary = await ai.summary(of: workout(minutes: 45), personalRecords: [])

        XCTAssertEqual(summary, "Strong session.")
        let requests = await transport.requests
        XCTAssertEqual(
            requests[0].system,
            "You are a supportive fitness coach. Be encouraging but realistic. Keep responses brief (2-3 sentences)."
        )
    }

    func testSummaryIsNilAndSendsNothingWhenTheSettingIsOff() async {
        let transport = ScriptedTransport([])
        let ai = WorkoutAI.scripted(transport, summariesEnabled: false)

        let summary = await ai.summary(of: workout(minutes: 45), personalRecords: [])

        XCTAssertNil(summary)
        let requests = await transport.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testSummaryIsNilWhenTheRequestFailsOrTheReplyIsEmpty() async {
        let failing = WorkoutAI.scripted(ScriptedTransport([.failure(.rejected(status: 500, message: nil))]))
        let failed = await failing.summary(of: workout(minutes: 45), personalRecords: [])
        XCTAssertNil(failed)

        let empty = WorkoutAI.scripted(ScriptedTransport([ScriptedTransport.text("  \n ")]))
        let blank = await empty.summary(of: workout(minutes: 45), personalRecords: [])
        XCTAssertNil(blank)

        let noText = WorkoutAI.scripted(ScriptedTransport([.reply(ModelReply(text: nil, toolCalls: [], stop: .endTurn))]))
        let missing = await noText.summary(of: workout(minutes: 45), personalRecords: [])
        XCTAssertNil(missing)
    }

    func testSummaryContextIsTheThreeMostRecentOtherCompletedWorkouts() async {
        let now = Date()
        func finished(_ name: String, daysAgo: Double) -> Workout {
            var workout = Workout(name: name, exercises: [])
            workout.completedAt = now.addingTimeInterval(-daysAgo * 86_400)
            return workout
        }
        let current = finished("Current Session", daysAgo: 0)
        let unfinished = Workout(name: "Never Finished", exercises: [])
        let history = [
            finished("Four Days Ago", daysAgo: 4),
            finished("One Day Ago", daysAgo: 1),
            current,
            unfinished,
            finished("Three Days Ago", daysAgo: 3),
            finished("Two Days Ago", daysAgo: 2)
        ]
        let transport = ScriptedTransport([ScriptedTransport.text("Nice.")])
        let ai = WorkoutAI.scripted(transport, history: history)

        _ = await ai.summary(of: current, personalRecords: [])

        let requests = await transport.requests
        let prompt = firstPrompt(requests[0])
        let recent = prompt.components(separatedBy: "RECENT TRAINING (for context):\n").last ?? ""
        XCTAssertTrue(recent.contains("One Day Ago"))
        XCTAssertTrue(recent.contains("Two Days Ago"))
        XCTAssertTrue(recent.contains("Three Days Ago"))
        XCTAssertFalse(recent.contains("Four Days Ago"))
        XCTAssertFalse(recent.contains("Never Finished"))
        // The current workout appears under WORKOUT: only, never as context.
        XCTAssertFalse(recent.contains("Current Session"))
    }
}
