import XCTest
@testable import IronPath

@MainActor
final class WorkoutAITests: XCTestCase {

    // MARK: - Helpers

    private final class LogBox {
        var entries: [APILogEntry] = []
    }

    private func call(_ id: String, _ name: String, _ input: [String: JSONValue] = [:]) -> ModelToolCall {
        ModelToolCall(id: id, name: name, input: .object(input))
    }

    private func buildCalls() -> [ModelToolCall] {
        [
            call("name", "set_workout_name", ["name": .string("Push Day")]),
            call("bench", "add_exercise", [
                "name": .string("Bench Press"),
                "sets": .int(3),
                "reps": .string("8-10"),
                "weight": .int(135),
                "rest_seconds": .int(90)
            ]),
            call("done", "finalize_workout", ["summary": .string("Chest focus")])
        ]
    }

    private func makeAI(
        _ transport: ScriptedTransport,
        provider: AIProviderType = .openai,
        clock: TestClock = TestClock(),
        lifter: UserProfile? = TestData.sampleUserProfile,
        connected: Bool = true,
        limits: WorkoutAI.Limits = WorkoutAI.Limits(),
        log: LogBox = LogBox(),
        providers: ((AIProviderType) -> Void)? = nil
    ) -> WorkoutAI {
        WorkoutAI(environment: WorkoutAI.Environment(
            lifter: { lifter },
            gym: { GymProfile.defaultProfile },
            history: { WorkoutHistory.inMemory() },
            connection: { connected ? (provider, "test-model", "test-key") : nil },
            summariesEnabled: { true },
            transport: { type in
                providers?(type)
                return transport
            },
            log: { log.entries.append($0) },
            clock: clock,
            limits: limits
        ))
    }

    private func assertUserTurn(_ turn: Turn, file: StaticString = #filePath, line: UInt = #line) {
        guard case .user = turn else {
            return XCTFail("Expected a user turn, got \(turn)", file: file, line: line)
        }
    }

    // MARK: - IronPath-1u8.8: tool results go back to the model

    func testOpenAIRunReturnsToolCallsAndResultsToTheModel() async throws {
        let first = [call("c1", "get_user_profile"), call("c2", "get_gym_equipment")]
        let transport = ScriptedTransport([
            ScriptedTransport.calls(first[0], first[1]),
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED: Workout meets all constraints.")
        ])
        let ai = makeAI(transport, provider: .openai)

        let workout = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(workout.name, "Push Day")
        XCTAssertEqual(workout.exercises.count, 1)

        let requests = await transport.requests
        // Two build turns plus the self-refine pass.
        XCTAssertEqual(requests.count, 3)

        XCTAssertEqual(requests[0].turns.count, 1)
        assertUserTurn(requests[0].turns[0])

        let second = requests[1].turns
        XCTAssertEqual(second.count, 3)
        assertUserTurn(second[0])
        XCTAssertEqual(second[1], .assistant(text: nil, toolCalls: first))
        guard case .toolResults(let results) = second[2] else {
            return XCTFail("Expected tool results, got \(second[2])")
        }
        XCTAssertEqual(results.map(\.callID), ["c1", "c2"])
        XCTAssertFalse(results[0].json.isEmpty)

        // On the wire for OpenAI: the assistant tool calls and one tool message per call.
        let body = try XCTUnwrap(JSONSerialization.jsonObject(
            with: OpenAIWireFormat().body(for: requests[1])
        ) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["system", "user", "assistant", "tool", "tool"])
        XCTAssertEqual(messages[3]["tool_call_id"] as? String, "c1")
        XCTAssertEqual(messages[4]["tool_call_id"] as? String, "c2")
    }

    func testEveryAssistantTurnWithToolCallsIsFollowedByMatchingResults() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(call("c1", "get_user_profile")),
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)

        _ = try await ai.generateWorkout(.type(.push))

        let sentRequests = await transport.requests
        let last = try XCTUnwrap(sentRequests.last)
        var index = 0
        while index < last.turns.count {
            if case .assistant(_, let toolCalls) = last.turns[index], !toolCalls.isEmpty {
                guard index + 1 < last.turns.count, case .toolResults(let results) = last.turns[index + 1] else {
                    return XCTFail("Assistant turn \(index) has no tool results after it")
                }
                XCTAssertEqual(results.map(\.callID), toolCalls.map(\.id))
            }
            index += 1
        }
    }

    // MARK: - Request count

    func testThreeRequestsAreSentWhenModelFinalizesOnTurnTwo() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(call("c1", "get_user_profile")),
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport, provider: .anthropic)

        _ = try await ai.generateWorkout(.type(.push))

        let requests = await transport.requests
        XCTAssertEqual(requests.count, 3)
        guard case .user(let refinePrompt) = try XCTUnwrap(requests[2].turns.last) else {
            return XCTFail("The refine request should end with a user turn")
        }
        XCTAssertTrue(refinePrompt.contains("VERIFICATION CHECKLIST"))
        XCTAssertTrue(refinePrompt.contains("Bench Press"))
    }

    func testRequestsCarryConnectionToolsAndLimits() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        var chosen: [AIProviderType] = []
        let ai = makeAI(transport, provider: .anthropic, providers: { chosen.append($0) })

        _ = try await ai.generateWorkout(.type(.push))

        let sentRequests = await transport.requests
        let request = try XCTUnwrap(sentRequests.first)
        XCTAssertEqual(chosen, [.anthropic])
        XCTAssertEqual(request.model, "test-model")
        XCTAssertEqual(request.apiKey, "test-key")
        XCTAssertEqual(request.timeout, .seconds(30))
        XCTAssertTrue(request.tools.contains { $0.name == "finalize_workout" })
        XCTAssertTrue(request.system.contains("expert personal trainer"))
    }

    func testRefineRunsEvenWhenModelStopsWithoutFinalizing() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1]),
            ScriptedTransport.text("Here is your workout."),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)

        let workout = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(workout.exercises.count, 1)
        let sent = await transport.requests.count
        XCTAssertEqual(sent, 3)
    }

    func testRefineFixesAreRunAndAnswered() async throws {
        let fix = call("fix", "set_workout_name", ["name": .string("Better Push Day")])
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.calls(fix)
        ])
        let log = LogBox()
        let ai = makeAI(transport, log: log)

        let workout = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(workout.name, "Better Push Day")
        XCTAssertTrue(log.entries.contains { $0.endpoint == "agentic://workout-generation/refine-fixes" })
    }

    // MARK: - Found by simulator testing (2026-11-28)

    func testTurnLimitWithExercisesStillReturnsTheWorkout() async throws {
        let add = buildCalls()[1]
        let transport = ScriptedTransport([
            ScriptedTransport.calls(add),
        ] + (2...5).map { ScriptedTransport.calls(call("c\($0)", "get_user_profile")) } + [
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)

        let workout = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(workout.exercises.count, 1)
        let sent = await transport.requests.count
        XCTAssertEqual(sent, 6, "five turns plus the refine pass")
    }

    func testFailedRefineRequestKeepsTheBuiltWorkout() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            .failure(.rejected(status: 500, message: "overloaded"))
        ])
        let ai = makeAI(transport)

        let workout = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(workout.name, "Push Day")
        XCTAssertEqual(workout.exercises.count, 1)
    }

    func testOutOfRangeToolInputBecomesErrorResultsNotACrash() async throws {
        func add(_ id: String, sets: JSONValue, weight: JSONValue, name: String = "Bench Press") -> ModelToolCall {
            call(id, "add_exercise", [
                "name": .string(name), "sets": sets, "reps": .string("8"),
                "weight": weight, "rest_seconds": .int(-30)
            ])
        }
        let bad = [
            add("zero", sets: .int(0), weight: .int(100)),
            add("negative", sets: .int(-2), weight: .int(100)),
            add("huge", sets: .int(1000), weight: .int(100)),
            add("heavy", sets: .int(3), weight: .double(1e9)),
            add("below", sets: .int(3), weight: .int(-50)),
            add("blank", sets: .int(3), weight: .int(100), name: "   "),
            call("pauses", "add_rest_pause_set", [
                "exercise_index": .int(0), "weight": .int(100), "num_pauses": .int(0), "pause_duration": .int(15)
            ]),
            call("drops", "add_drop_set", [
                "exercise_index": .int(0), "starting_weight": .int(100), "num_drops": .int(-1)
            ]),
            call("limit", "get_workout_history", ["limit": .int(-5)]),
        ]
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[1]),
            ScriptedTransport.calls(bad[0], bad[1], bad[2], bad[3], bad[4], bad[5], bad[6], bad[7], bad[8]),
            ScriptedTransport.calls(buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)

        let workout = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(workout.exercises.count, 1, "only the valid exercise was added")
        let requests = await transport.requests
        guard case .toolResults(let results) = try XCTUnwrap(requests[2].turns.last) else {
            return XCTFail("third request should end with the tool results")
        }
        let errors = Dictionary(uniqueKeysWithValues: results.map { ($0.callID, $0.isError) })
        for id in ["zero", "negative", "huge", "heavy", "below", "blank", "pauses", "drops"] {
            XCTAssertEqual(errors[id], true, "\(id) should be an error result")
        }
        XCTAssertEqual(errors["limit"], false, "a bad limit is clamped, not an error")
    }

    // MARK: - Limits

    func testTurnLimitStopsTheRun() async {
        let transport = ScriptedTransport((1...5).map {
            ScriptedTransport.calls(call("c\($0)", "get_user_profile"))
        })
        let ai = makeAI(transport)

        do {
            _ = try await ai.generateWorkout(.type(.push))
            XCTFail("Expected the turn limit to stop the run")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .turnLimitReached(5))
        }
        let sent = await transport.requests.count
        XCTAssertEqual(sent, 5)
    }

    func testHardDeadlineEndsARunWhoseRequestNeverReturns() async {
        let transport = ScriptedTransport([.hang])
        let ai = makeAI(transport, clock: TestClock(parksLongSleeps: false))

        do {
            _ = try await ai.generateWorkout(.type(.push))
            XCTFail("Expected the deadline to end the run")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .timedOut)
        }
    }

    func testSendsAreSpacedByTheMinimumSpacing() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(call("c1", "get_user_profile")),
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let clock = TestClock()
        let ai = makeAI(transport, clock: clock)

        _ = try await ai.generateWorkout(.type(.push))

        // The clock never advances, so each of the second and third sends waits the full spacing.
        XCTAssertEqual(clock.sleeps.filter { $0 == .seconds(1) }.count, 2)
    }

    // MARK: - Cancellation

    func testCancellationSurfacesAsCancellationError() async throws {
        let transport = ScriptedTransport([.hang])
        let ai = makeAI(transport)

        let task = Task { try await ai.generateWorkout(.type(.push)) }

        for _ in 0..<500 {
            if await transport.requests.count > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let sent = await transport.requests.count
        XCTAssertEqual(sent, 1)

        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            // expected
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }
    }

    // MARK: - Tools

    func testThrowingToolBecomesAnErrorResultForTheModel() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(call("bad", "no_such_tool")),
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)

        let workout = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(workout.exercises.count, 1)
        let sentRequests = await transport.requests
        let second = try XCTUnwrap(sentRequests[1].turns.last)
        guard case .toolResults(let results) = second else {
            return XCTFail("Expected tool results, got \(second)")
        }
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].callID, "bad")
        XCTAssertTrue(results[0].isError)
        XCTAssertTrue(results[0].json.contains("no_such_tool"))
    }

    // MARK: - Request to prompt

    func testDeloadFlagReachesThePromptAndTheWorkout() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)

        let workout = try await ai.generateWorkout(.type(.push, isDeload: true))

        XCTAssertTrue(workout.isDeload)
        let sentRequests = await transport.requests
        let first = try XCTUnwrap(sentRequests.first?.turns.first)
        guard case .user(let prompt) = first else { return XCTFail("Expected a user turn") }
        XCTAssertTrue(prompt.contains("DELOAD"))
    }

    func testLifterDecidesLeavesTheWorkoutTypeToTheModel() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)

        let workout = try await ai.generateWorkout()

        XCTAssertFalse(workout.isDeload)
        let sentRequests = await transport.requests
        let first = try XCTUnwrap(sentRequests.first?.turns.first)
        guard case .user(let prompt) = first else { return XCTFail("Expected a user turn") }
        XCTAssertTrue(prompt.contains("decide what type of workout"))
        XCTAssertTrue(prompt.contains("Training style:"))
    }

    // MARK: - Progress and logging

    func testProgressEndsWithCompleted() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(call("c1", "get_user_profile")),
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let ai = makeAI(transport)
        var messages: [String] = []

        _ = try await ai.generateWorkout(.type(.push), progress: { messages.append($0.message ?? "") })

        XCTAssertEqual(messages.first, "Gathering information...")
        XCTAssertTrue(messages.contains("Finalizing..."))
        XCTAssertEqual(messages.last, "Complete")
    }

    func testRunLogsStartRefineAndCompletion() async throws {
        let transport = ScriptedTransport([
            ScriptedTransport.calls(buildCalls()[0], buildCalls()[1], buildCalls()[2]),
            ScriptedTransport.text("VERIFIED")
        ])
        let log = LogBox()
        let ai = makeAI(transport, log: log)

        _ = try await ai.generateWorkout(.type(.push))

        XCTAssertEqual(log.entries.map(\.endpoint), [
            "agentic://workout-generation/start",
            "agentic://workout-generation/refine",
            "agentic://workout-generation/complete"
        ])
    }

    // MARK: - Failures

    func testNotConfiguredWhenThereIsNoConnection() async {
        let transport = ScriptedTransport([])
        let ai = makeAI(transport, connected: false)

        XCTAssertFalse(ai.isReady)
        do {
            _ = try await ai.generateWorkout()
            XCTFail("Expected notConfigured")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .notConfigured)
        }
        let sent = await transport.requests.count
        XCTAssertEqual(sent, 0)
    }

    func testOnboardingIncompleteWhenThereIsNoLifter() async {
        let transport = ScriptedTransport([])
        let ai = makeAI(transport, lifter: nil)

        do {
            _ = try await ai.generateWorkout()
            XCTFail("Expected onboardingIncomplete")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .onboardingIncomplete)
        }
        let sent = await transport.requests.count
        XCTAssertEqual(sent, 0)
    }

    func testIsReadyWhenConnected() {
        XCTAssertTrue(makeAI(ScriptedTransport([])).isReady)
    }

    func testRunWithNoExercisesFails() async {
        let transport = ScriptedTransport([ScriptedTransport.text("I cannot help with that.")])
        let ai = makeAI(transport)

        do {
            _ = try await ai.generateWorkout(.type(.push))
            XCTFail("Expected noExercisesAdded")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .noExercisesAdded)
        }
        let sent = await transport.requests.count
        XCTAssertEqual(sent, 1)
    }

    func testTransportFailuresBecomeDisplayReadyErrors() async {
        let transport = ScriptedTransport([.failure(.rejected(status: 401, message: "invalid x-api-key"))])
        let ai = makeAI(transport)

        do {
            _ = try await ai.generateWorkout(.type(.push))
            XCTFail("Expected a transport error")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .transport(.rejected(status: 401, message: "invalid x-api-key")))
            XCTAssertEqual(
                error.localizedDescription,
                "The AI provider rejected your API key. Check it in the Profile tab."
            )
        }
    }

    func testMalformedReplyBecomesUnusableReply() async {
        let transport = ScriptedTransport([.failure(.malformedReply("Arguments for x are not a JSON object"))])
        let ai = makeAI(transport)

        do {
            _ = try await ai.generateWorkout(.type(.push))
            XCTFail("Expected unusableReply")
        } catch {
            XCTAssertEqual(error as? WorkoutAIError, .unusableReply("Arguments for x are not a JSON object"))
        }
    }

    func testEveryErrorDescriptionIsPlainText() {
        let errors: [WorkoutAIError] = [
            .onboardingIncomplete, .notConfigured, .timedOut, .turnLimitReached(5), .noExercisesAdded,
            .transport(.notConfigured), .transport(.rateLimited(retryAfter: nil)),
            .transport(.rateLimited(retryAfter: .seconds(20))),
            .transport(.rejected(status: 500, message: nil)),
            .transport(.rejected(status: 400, message: "bad model")),
            .transport(.unreachable("NSURLErrorDomain -1009")), .transport(.timedOut),
            .unusableReply("detail")
        ]
        for error in errors {
            let text = error.errorDescription ?? ""
            XCTAssertFalse(text.isEmpty, "\(error)")
            XCTAssertFalse(text.contains("Domain"), "\(error)")
            XCTAssertFalse(text.contains("WorkoutAIError"), "\(error)")
            XCTAssertFalse(text.contains("TransportError"), "\(error)")
        }
    }
}
