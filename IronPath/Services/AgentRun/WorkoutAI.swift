import Foundation

// MARK: - Workout AI

/// Everything the app asks of a language model about a workout. `generateWorkout` performs
/// an Agent Run: one conversation with the model, from the lifter's request to a finished
/// workout. The other operations (`replacement`, `customExercise`, `exercises`,
/// `estimatedCalories`, `summary`; see WorkoutAI+SingleRequests.swift) are one request each.
///
/// The module owns the conversation as `[Turn]`, the turn loop, the self-refine pass,
/// spacing between requests, the hard deadline, and cancellation. Provider, model and key
/// are read once at the start of each call. It talks to the model only through a
/// `ModelTransport`, so tests script the transport instead of the network.
@MainActor
final class WorkoutAI {
    let environment: Environment

    init(environment: Environment) {
        self.environment = environment
    }

    /// Whether a provider, model and API key are configured.
    var isReady: Bool {
        environment.connection() != nil
    }

    /// Performs one Agent Run and returns the workout. Does not save it.
    ///
    /// - Parameter progress: called on the main actor, in order, ending with `.completed` on success.
    /// - Throws: `WorkoutAIError`, or `CancellationError` when the calling task is cancelled.
    func generateWorkout(
        _ request: WorkoutRequest = .lifterDecides,
        progress: (@MainActor (AgentProgress) -> Void)? = nil
    ) async throws -> Workout {
        guard let lifter = environment.lifter() else {
            throw WorkoutAIError.onboardingIncomplete
        }
        guard let connection = environment.connection() else {
            throw WorkoutAIError.notConfigured
        }

        let builder = AgentWorkoutBuilder(
            workoutType: request.workoutType?.rawValue,
            targetMuscleGroups: request.workoutType?.targetMuscleGroups,
            userNotes: notes(for: request, lifter: lifter),
            techniqueOptions: request.techniques
                ?? WorkoutGenerationOptions().applying(globalSettings: lifter.workoutPreferences.advancedTechniqueSettings),
            profile: lifter,
            gymProfile: environment.gym() ?? .defaultProfile,
            history: environment.history()
        )

        return try await perform(
            clock: environment.clock,
            transport: environment.transport(connection.provider),
            connection: connection,
            builder: builder,
            request: request,
            progress: progress
        )
    }

    // MARK: - Request

    private func notes(for request: WorkoutRequest, lifter: UserProfile) -> String? {
        if request.workoutType == nil {
            return "Training style: \(lifter.workoutPreferences.trainingStyle.rawValue)"
        }
        return request.notes.isEmpty ? nil : request.notes
    }

    // MARK: - Deadline

    private enum Outcome {
        case finished(Workout)
        case deadline
    }

    /// Races the run against the total time limit. The limit covers the whole run,
    /// including a request that is in flight when it expires.
    private func perform<C: Clock<Duration>>(
        clock: C,
        transport: any ModelTransport,
        connection: Connection,
        builder: AgentWorkoutBuilder,
        request: WorkoutRequest,
        progress: (@MainActor (AgentProgress) -> Void)?
    ) async throws -> Workout {
        let limits = environment.limits

        return try await withThrowingTaskGroup(of: Outcome.self) { group in
            group.addTask { @MainActor in
                .finished(try await self.agentRun(
                    clock: clock,
                    transport: transport,
                    connection: connection,
                    builder: builder,
                    request: request,
                    progress: progress
                ))
            }
            group.addTask {
                try await clock.sleep(for: limits.total)
                return .deadline
            }
            defer { group.cancelAll() }

            guard let first = try await group.next() else {
                throw WorkoutAIError.timedOut
            }
            switch first {
            case .finished(let workout):
                return workout
            case .deadline:
                throw WorkoutAIError.timedOut
            }
        }
    }

    // MARK: - Agent Run

    private func agentRun<C: Clock<Duration>>(
        clock: C,
        transport: any ModelTransport,
        connection: Connection,
        builder: AgentWorkoutBuilder,
        request: WorkoutRequest,
        progress: (@MainActor (AgentProgress) -> Void)?
    ) async throws -> Workout {
        let limits = environment.limits
        let startedAt = Date()
        let tools = WorkoutAgentTools.allTools(unit: builder.weightUnit).compactMap(Self.toolSpec)
        let system = WorkoutAgentTools.buildAgentSystemPrompt(
            techniqueOptions: builder.techniqueOptions,
            weightUnit: builder.weightUnit
        )
        let opening = WorkoutAgentTools.buildAgentUserPrompt(
            workoutType: builder.workoutType,
            targetMuscleGroups: builder.targetMuscleGroups,
            userNotes: builder.userNotes,
            isDeload: request.isDeload
        )

        var turns: [Turn] = [.user(opening)]
        var lastSend: C.Instant?
        var modelTurns = 0
        var modelStopped = false

        func report(_ state: AgentState, message: String? = nil) {
            progress?(AgentProgress(
                state: state,
                iteration: modelTurns,
                maxIterations: limits.maxTurns,
                exerciseCount: builder.exercises.count,
                lastToolCall: builder.lastToolCall,
                message: message ?? state.displayName
            ))
        }

        /// One request, at least `minSpacing` after the previous one.
        func send() async throws -> ModelReply {
            try Task.checkCancellation()
            if let previous = lastSend {
                let elapsed = previous.duration(to: clock.now)
                if elapsed < limits.minSpacing {
                    try await clock.sleep(for: limits.minSpacing - elapsed)
                }
            }
            try Task.checkCancellation()

            let modelRequest = ModelRequest(
                model: connection.model,
                apiKey: connection.apiKey,
                system: system,
                turns: turns,
                tools: tools,
                toolChoice: .auto,
                maxOutputTokens: 4096,
                timeout: limits.perRequest
            )

            defer { lastSend = clock.now }
            do {
                return try await transport.send(modelRequest)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as TransportError {
                throw WorkoutAIError(error)
            } catch {
                throw WorkoutAIError.transport(.unreachable(error.localizedDescription))
            }
        }

        /// Records the assistant turn, runs its tool calls, and records exactly one result per call.
        /// Returns the number of calls.
        @discardableResult
        func answer(_ reply: ModelReply) async throws -> Int {
            turns.append(.assistant(text: reply.text, toolCalls: reply.toolCalls))
            guard !reply.toolCalls.isEmpty else { return 0 }

            let calls = reply.toolCalls.map { call in
                ToolCall(
                    id: call.id,
                    name: call.name,
                    input: call.input.foundationObject as? [String: Any] ?? [:]
                )
            }
            let results = try await builder.executeTools(calls)
            turns.append(.toolResults(results.map {
                ModelToolResult(callID: $0.toolCallId, json: $0.contentAsJSON(), isError: $0.isError)
            }))
            return calls.count
        }

        log(
            endpoint: "agentic://workout-generation/start",
            method: "START",
            headers: ["workout_type": builder.workoutType ?? "unknown"],
            requestBody: "Starting agentic workout generation",
            responseBody: "Max turns: \(limits.maxTurns)",
            duration: 0
        )

        // Turn loop: the model gathers context, builds the workout, and finalizes.
        while !builder.isFinalized && modelTurns < limits.maxTurns {
            modelTurns += 1

            if modelTurns <= 2 {
                report(.gathering)
            } else if builder.exercises.isEmpty {
                report(.planning)
            } else {
                report(.building)
            }

            let reply = try await send()
            let callCount = try await answer(reply)

            // A reply without tool calls ends the run, whatever its stop reason.
            if callCount == 0 {
                modelStopped = true
                break
            }

            if builder.isFinalized {
                report(.finalizing)
            }
        }

        // Out of turns with nothing built: the run failed. Out of turns with
        // exercises added still returns a workout, like a run that ends without
        // finalize_workout.
        if !builder.isFinalized && !modelStopped && builder.exercises.isEmpty {
            throw WorkoutAIError.turnLimitReached(limits.maxTurns)
        }

        // Self-refine pass: one more request that asks the model to check its work.
        if !builder.exercises.isEmpty {
            let summary = builder.buildWorkoutSummary()
            log(
                endpoint: "agentic://workout-generation/refine",
                method: "REFINE",
                headers: ["turns": String(modelTurns)],
                requestBody: "Starting Self-Refine pass",
                responseBody: summary,
                duration: 0
            )

            turns.append(.user(WorkoutAgentTools.buildRefinementPrompt(
                workoutSummary: summary,
                userConstraints: builder.buildUserConstraints()
            )))
            report(.building)

            // The refine pass is polish on a workout that already exists: if its
            // request fails, keep the workout. Cancellation still propagates.
            let fixes: Int
            do {
                let reply = try await send()
                fixes = try await answer(reply)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                log(
                    endpoint: "agentic://workout-generation/refine-failed",
                    method: "REFINE",
                    headers: [:],
                    requestBody: "Self-Refine request failed; keeping the built workout",
                    responseBody: error.localizedDescription,
                    duration: 0
                )
                fixes = 0
            }
            if fixes > 0 {
                log(
                    endpoint: "agentic://workout-generation/refine-fixes",
                    method: "REFINE",
                    headers: ["fixes_applied": String(fixes)],
                    requestBody: "Applied refinement fixes",
                    responseBody: "\(fixes) tool call(s)",
                    duration: 0
                )
            }
        }

        guard !builder.exercises.isEmpty else {
            throw WorkoutAIError.noExercisesAdded
        }

        report(.completed)

        var workout: Workout
        do {
            workout = try builder.buildWorkout()
        } catch {
            throw WorkoutAIError.noExercisesAdded
        }
        workout.isDeload = request.isDeload || workout.isDeload

        log(
            endpoint: "agentic://workout-generation/complete",
            method: "DONE",
            headers: ["turns": String(modelTurns)],
            requestBody: "Agentic workout generation completed",
            responseBody: "Workout: \(workout.name), Exercises: \(workout.exercises.count)",
            duration: Date().timeIntervalSince(startedAt)
        )

        return workout
    }

    static func toolSpec(from definition: [String: Any]) -> ToolSpec? {
        guard let name = definition["name"] as? String,
              let description = definition["description"] as? String,
              let schema = definition["input_schema"] as? [String: Any],
              let inputSchema = JSONValue(foundation: schema) else {
            return nil
        }
        return ToolSpec(name: name, description: description, inputSchema: inputSchema)
    }

    private func log(
        endpoint: String,
        method: String,
        headers: [String: String],
        requestBody: String,
        responseBody: String,
        duration: TimeInterval
    ) {
        environment.log(APILogEntry(
            endpoint: endpoint,
            method: method,
            requestHeaders: headers,
            requestBody: requestBody,
            responseStatusCode: 200,
            responseBody: responseBody,
            duration: duration
        ))
    }
}

// MARK: - Request

/// What the lifter asked for.
nonisolated struct WorkoutRequest: Sendable {
    /// nil lets the model choose from the lifter's split and history.
    var workoutType: WorkoutType?
    var notes: String
    var isDeload: Bool
    /// nil uses the lifter's global technique settings.
    var techniques: WorkoutGenerationOptions?

    /// No type, no notes: the model decides what the lifter should do today.
    static let lifterDecides = WorkoutRequest(workoutType: nil, notes: "", isDeload: false, techniques: nil)

    static func type(
        _ type: WorkoutType,
        notes: String = "",
        isDeload: Bool = false,
        techniques: WorkoutGenerationOptions? = nil
    ) -> WorkoutRequest {
        WorkoutRequest(workoutType: type, notes: notes, isDeload: isDeload, techniques: techniques)
    }
}

// MARK: - Errors

/// Why a call to `WorkoutAI` failed. `errorDescription` is written for the lifter.
enum WorkoutAIError: LocalizedError, Equatable {
    case onboardingIncomplete
    case notConfigured
    case timedOut
    case turnLimitReached(Int)
    case noExercisesAdded
    case transport(TransportError)
    case unusableReply(String)

    /// Maps a transport failure; a malformed reply and a missing key have their own cases.
    init(_ error: TransportError) {
        switch error {
        case .notConfigured: self = .notConfigured
        case .malformedReply(let detail): self = .unusableReply(detail)
        default: self = .transport(error)
        }
    }

    var errorDescription: String? {
        switch self {
        case .onboardingIncomplete:
            return "Please complete onboarding before generating a workout."
        case .notConfigured:
            return "Please configure your AI provider in the Profile tab before generating workouts."
        case .timedOut:
            return "Workout generation took too long. Please try again."
        case .turnLimitReached:
            return "The AI didn't finish building your workout. Please try again."
        case .noExercisesAdded:
            return "The AI didn't add any exercises to your workout. Please try again."
        case .transport(let error):
            return error.displayText
        case .unusableReply:
            return "The AI provider sent a reply the app couldn't read. Please try again."
        }
    }
}

extension TransportError {
    /// A sentence for the lifter.
    var displayText: String {
        switch self {
        case .notConfigured:
            return "Please configure your AI provider in the Profile tab before generating workouts."
        case .rateLimited(let retryAfter):
            if let retryAfter {
                let seconds = Int(retryAfter.components.seconds)
                return "The AI provider is limiting requests. Please try again in \(max(seconds, 1)) seconds."
            }
            return "The AI provider is limiting requests. Please wait a moment and try again."
        case .rejected(let status, let message):
            if status == 401 || status == 403 {
                return "The AI provider rejected your API key. Check it in the Profile tab."
            }
            if let message, !message.isEmpty {
                return "The AI provider returned an error (\(status)): \(message)"
            }
            return "The AI provider returned an error (\(status)). Please try again."
        case .unreachable:
            return "Couldn't reach the AI provider. Check your connection and try again."
        case .timedOut:
            return "The AI provider took too long to respond. Please try again."
        case .malformedReply:
            return "The AI provider sent a reply the app couldn't read. Please try again."
        }
    }
}

// MARK: - Environment

extension WorkoutAI {
    /// The provider, model and key for one call.
    typealias Connection = (provider: AIProviderType, model: String, apiKey: String)

    nonisolated struct Limits: Sendable {
        /// Model turns in the build loop; the self-refine pass is one more request.
        var maxTurns = 5
        /// Hard deadline on the whole run.
        var total: Duration = .seconds(180)
        var perRequest: Duration = .seconds(30)
        /// Per-request limit for the single-request operations, whose replies (a list of
        /// exercises) are longer than an Agent Run turn.
        var singleRequest: Duration = .seconds(60)
        /// Least time between the end of one request and the start of the next.
        var minSpacing: Duration = .seconds(1)
    }

    /// Everything `WorkoutAI` reads from outside itself. Tests replace fields; the app uses `.live(gym:)`.
    nonisolated struct Environment: Sendable {
        var lifter: @MainActor () -> UserProfile?
        var gym: @MainActor () -> GymProfile?
        var history: @MainActor () -> WorkoutHistory
        var connection: @MainActor () -> Connection?
        var summariesEnabled: @MainActor () -> Bool
        var transport: @MainActor (AIProviderType) -> any ModelTransport
        var log: @MainActor (APILogEntry) -> Void
        var clock: any Clock<Duration>
        var limits = Limits()

        /// `gym` reads the active Gym Profile from the app's `GymProfiles`; `history` is the app's Workout History.
        nonisolated static func live(
            gym: @escaping @MainActor () -> GymProfile?,
            history: WorkoutHistory
        ) -> Environment {
            Environment(
                lifter: { CloudSyncManager.shared.loadUserProfile() },
                gym: gym,
                history: { history },
                connection: {
                    let manager = AIProviderManager.shared
                    let provider = manager.selectedProviderType
                    guard let key = manager.getAPIKey(for: provider), !key.isEmpty else { return nil }
                    return (provider, manager.currentModelId, key)
                },
                summariesEnabled: { AppSettings.shared.showAIWorkoutSummary },
                transport: { provider in
                    let format: any WireFormat = switch provider {
                    case .anthropic: AnthropicWireFormat()
                    case .openai: OpenAIWireFormat()
                    }
                    return HTTPModelTransport(format: format) { entry in
                        Task { @MainActor in APIDebugManager.shared.log(entry) }
                    }
                },
                log: { APIDebugManager.shared.log($0) },
            clock: ContinuousClock()
            )
        }
    }
}
