import Foundation

// MARK: - Single-request operations

/// Operations that are one request and one reply, as opposed to an Agent Run.
///
/// Model output is untrusted: every parser here throws `WorkoutAIError.unusableReply` or
/// falls back to a safe value instead of trapping on odd input.
extension WorkoutAI {
    private static let jsonSystemPrompt =
        "You are a fitness expert. Respond only with valid JSON - no markdown, no explanations."
    private static let equipmentToolName = "generate_equipment_exercises"

    /// Calories shown when the model gives no usable estimate: minutes times this rate.
    private static let fallbackCaloriesPerMinute = 5.0
    /// An estimate is never shown below this.
    private static let calorieFloor = 50

    // MARK: Replace exercise

    /// Asks the model for an exercise to take the place of `exercise` in `workout`.
    ///
    /// - Parameter reason: why the lifter wants a replacement; may be empty.
    func replacement(
        for exercise: WorkoutExercise,
        in workout: Workout,
        reason: String = ""
    ) async throws -> WorkoutExercise {
        guard let lifter = environment.lifter() else {
            throw WorkoutAIError.onboardingIncomplete
        }
        let connection = try requireConnection()

        let availableEquipment = environment.gym()?.availableEquipment ?? lifter.availableEquipment
        let availableExercises = AIProviderHelpers.getAvailableExercisesPrompt(
            muscleGroups: exercise.exercise.primaryMuscleGroups,
            availableEquipment: availableEquipment,
            availableMachines: environment.gym()?.availableMachines ?? []
        )
        let prompt = AIProviderHelpers.buildExerciseReplacementPrompt(
            exercise: exercise,
            profile: lifter,
            reason: reason,
            currentWorkout: workout,
            availableExercises: availableExercises
        )

        let reply = try await ask(connection, system: Self.jsonSystemPrompt, user: prompt)
        return try Self.parseReplacement(reply, replacing: exercise)
    }

    // MARK: Custom exercise

    /// Asks the model to create an exercise from the lifter's description.
    func customExercise(describedAs text: String) async throws -> Exercise {
        guard let lifter = environment.lifter() else {
            throw WorkoutAIError.onboardingIncomplete
        }
        let connection = try requireConnection()

        let prompt = AIProviderHelpers.buildCustomExercisePrompt(
            description: text,
            availableEquipment: lifter.availableEquipment
        )

        let reply = try await ask(connection, system: Self.jsonSystemPrompt, user: prompt)
        return try Self.parseCustomExercise(reply)
    }

    // MARK: Equipment exercises

    /// Asks the model for exercises that can be done with a piece of custom equipment,
    /// leaving out names already in the exercise library.
    func exercises(
        forEquipmentNamed name: String,
        type: CustomEquipment.CustomEquipmentType
    ) async throws -> [ExerciseDraft] {
        let connection = try requireConnection()

        let existingNames = CustomExerciseStore.shared.getAllExerciseNames()
        guard let tool = AITools.equipmentExerciseTools.first.flatMap(Self.toolSpec(from:)) else {
            throw WorkoutAIError.unusableReply("The equipment exercise tool definition is invalid")
        }

        let reply = try await ask(
            connection,
            system: AITools.buildEquipmentExercisesSystemPrompt(),
            user: AITools.buildEquipmentExercisesUserPrompt(
                equipmentName: name,
                equipmentType: type,
                existingExerciseNames: existingNames
            ),
            tool: tool,
            maxOutputTokens: 8192
        )
        return try Self.parseEquipmentExercises(reply)
    }

    // MARK: Calories

    /// An estimate of calories burned. Never throws and is never below 50: when the model is
    /// unavailable or gives nothing usable, five calories per minute of the workout.
    func estimatedCalories(for workout: Workout) async -> Int {
        let fallback = Self.fallbackCalories(for: workout)
        guard let connection = environment.connection() else { return fallback }

        let summary = HealthKitManager.shared.createWorkoutSummaryForCalorieEstimation(
            workout: workout,
            userProfile: environment.lifter()
        )
        do {
            let reply = try await ask(
                connection,
                system: "You are a fitness expert. Respond with only a number.",
                user: AIProviderHelpers.buildCalorieEstimationPrompt(workoutSummary: summary)
            )
            guard let text = reply.text else { return fallback }
            // A reply with no usable number gets the same fallback as a failed request.
            guard let calories = Self.parseCalories(text) else { return fallback }
            return max(calories, Self.calorieFloor)
        } catch {
            return fallback
        }
    }

    // MARK: Summary

    /// Two or three encouraging sentences about a finished workout, or nil when the lifter
    /// turned summaries off, nothing is configured, or the request failed.
    func summary(of workout: Workout, personalRecords: [PersonalRecord]) async -> String? {
        guard environment.summariesEnabled(), let connection = environment.connection() else {
            return nil
        }

        // The three most recent completed workouts other than this one.
        let recentWorkouts = environment.history().workouts
            .filter { $0.id != workout.id && $0.completedAt != nil }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            .prefix(3)

        let prompt = AIProviderHelpers.buildWorkoutSummaryPrompt(
            workout: workout,
            recentWorkouts: Array(recentWorkouts),
            personalRecords: personalRecords
        )

        do {
            let reply = try await ask(
                connection,
                system: "You are a supportive fitness coach. Be encouraging but realistic. Keep responses brief (2-3 sentences).",
                user: prompt
            )
            let text = reply.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : text
        } catch {
            AppLogger.ai.error("Failed to generate AI summary", error: error)
            return nil
        }
    }

    // MARK: - Request

    private func requireConnection() throws -> Connection {
        guard let connection = environment.connection() else {
            throw WorkoutAIError.notConfigured
        }
        return connection
    }

    /// One request, one reply. Transport failures become `WorkoutAIError`; cancellation passes through.
    private func ask(
        _ connection: Connection,
        system: String,
        user: String,
        tool: ToolSpec? = nil,
        maxOutputTokens: Int = 4096
    ) async throws -> ModelReply {
        let request = ModelRequest(
            model: connection.model,
            apiKey: connection.apiKey,
            system: system,
            turns: [.user(user)],
            tools: tool.map { [$0] } ?? [],
            toolChoice: tool.map { .required($0.name) } ?? .auto,
            maxOutputTokens: maxOutputTokens,
            timeout: environment.limits.singleRequest
        )

        do {
            return try await environment.transport(connection.provider).send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TransportError {
            throw WorkoutAIError(error)
        } catch {
            throw WorkoutAIError.transport(.unreachable(error.localizedDescription))
        }
    }

    // MARK: - Parsing

    /// The JSON object in a reply that may wrap it in prose or a code fence.
    private static func jsonData(from reply: ModelReply) throws -> Data {
        guard let text = reply.text, !text.isEmpty else {
            throw WorkoutAIError.unusableReply("The reply had no text")
        }
        var json = text
        if let start = text.firstIndex(of: "{"),
           let end = text.lastIndex(of: "}"),
           start <= end {
            json = String(text[start...end])
        }
        guard let data = json.data(using: .utf8) else {
            throw WorkoutAIError.unusableReply("The reply was not valid text")
        }
        return data
    }

    static func parseReplacement(_ reply: ModelReply, replacing original: WorkoutExercise) throws -> WorkoutExercise {
        let parsed: ExerciseJSON
        do {
            parsed = try JSONDecoder().decode(ExerciseJSON.self, from: try jsonData(from: reply))
        } catch let error as WorkoutAIError {
            throw error
        } catch {
            throw WorkoutAIError.unusableReply("The replacement was not the expected JSON")
        }

        let name = parsed.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw WorkoutAIError.unusableReply("The replacement had no exercise name")
        }

        let exercise = AgentToolExecutor.resolveExercise(
            named: name,
            primaryMuscleGroups: muscleGroups(parsed.primaryMuscles),
            equipment: Equipment.fromString(parsed.equipment)
        )

        // Bounds keep a wild number from the model from producing a degenerate workout.
        let setCount = min(max(parsed.sets, 1), 20)
        let targetReps = min(max(Int(parsed.reps.components(separatedBy: "-").first ?? "10") ?? 10, 1), 100)
        let restSeconds = min(max(parsed.restSeconds, 0), 3600)
        let weight = parsed.weight.flatMap { $0.isFinite && $0 >= 0 && $0 <= 10_000 ? $0 : nil }

        let sets = (1...setCount).map { setNumber in
            ExerciseSet(
                setNumber: setNumber,
                setType: .standard,
                targetReps: targetReps,
                weight: weight,
                restPeriod: TimeInterval(restSeconds)
            )
        }

        return WorkoutExercise(
            exercise: exercise,
            sets: sets,
            orderIndex: original.orderIndex,
            notes: parsed.notes ?? ""
        )
    }

    static func parseCustomExercise(_ reply: ModelReply) throws -> Exercise {
        let parsed: CustomExerciseJSON
        do {
            parsed = try JSONDecoder().decode(CustomExerciseJSON.self, from: try jsonData(from: reply))
        } catch let error as WorkoutAIError {
            throw error
        } catch {
            throw WorkoutAIError.unusableReply("The exercise was not the expected JSON")
        }

        let name = parsed.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw WorkoutAIError.unusableReply("The exercise had no name")
        }

        return Exercise(
            name: name,
            primaryMuscleGroups: muscleGroups(parsed.primaryMuscles),
            secondaryMuscleGroups: muscleGroups(parsed.secondaryMuscles),
            equipment: Equipment.fromString(parsed.equipment),
            difficulty: difficulty(parsed.difficulty),
            instructions: parsed.instructions,
            formTips: parsed.formTips,
            isCustom: true
        )
    }

    static func parseEquipmentExercises(_ reply: ModelReply) throws -> [ExerciseDraft] {
        guard let call = reply.toolCalls.first(where: { $0.name == equipmentToolName }) ?? reply.toolCalls.first else {
            throw WorkoutAIError.unusableReply("The reply had no tool call")
        }
        guard let input = call.input.foundationObject as? [String: Any] else {
            throw WorkoutAIError.unusableReply("The tool call input was not an object")
        }
        return try AIToolParser.parseEquipmentExercises(from: input).exercises
    }

    // The prompts show lowercase names while the enums are capitalized, so match without case.
    private static func muscleGroups(_ names: [String]) -> Set<MuscleGroup> {
        Set(names.compactMap { name in
            let wanted = name.trimmingCharacters(in: .whitespaces).lowercased()
            return MuscleGroup.allCases.first { $0.rawValue.lowercased() == wanted }
        })
    }

    private static func difficulty(_ name: String) -> ExerciseDifficulty {
        let wanted = name.trimmingCharacters(in: .whitespaces).lowercased()
        return ExerciseDifficulty.allCases.first { $0.rawValue.lowercased() == wanted } ?? .intermediate
    }

    /// The first number from 1 to 4999 in the text, or 200 when there is none.
    /// The first plausible calorie count in the reply, or nil when there is none.
    static func parseCalories(_ text: String) -> Int? {
        text.components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { Int($0) }
            .first { $0 > 0 && $0 < 5000 }
    }

    static func fallbackCalories(for workout: Workout) -> Int {
        let minutes = (workout.duration ?? 0) / 60
        let estimate = minutes * fallbackCaloriesPerMinute
        guard estimate.isFinite else { return calorieFloor }
        // Clamped before converting: Int(_:) traps on values out of range.
        return max(Int(min(max(estimate, 0), 100_000)), calorieFloor)
    }
}
