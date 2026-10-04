import Foundation

// Compiled into both the iPhone app and the watch app. Keep it Foundation-only.

/// Keys for the WatchConnectivity dictionaries exchanged between the two apps.
nonisolated enum WatchMessageKey {
    /// Application context (phone → watch): an encoded `WatchContext`.
    static let context = "context"
    /// User info transfer (watch → phone): an encoded, finished `WatchSession`.
    static let result = "result"
}

/// What the phone tells the watch to show on its home screen.
struct WatchContext: Codable, Equatable {
    enum Status: String, Codable {
        /// `session` is today's planned workout.
        case ready
        /// No training plan has been created on the phone.
        case noPlan
        /// Every session in the current mesocycle has been logged.
        case mesocycleComplete
        /// A workout is already running in the iPhone app.
        case workoutOnPhone
    }

    var status: Status
    var session: WatchSession?
    var sentAt: Date

    func encoded() throws -> Data { try JSONEncoder().encode(self) }

    static func decode(_ data: Data) throws -> WatchContext {
        try JSONDecoder().decode(WatchContext.self, from: data)
    }
}

/// A workout as the watch runs it. The phone builds one from its `Workout`; the watch fills in
/// the actual values and sends it back when the workout ends.
struct WatchSession: Codable, Equatable, Identifiable {
    /// The phone workout's id, used to skip duplicate results.
    var id: UUID
    var name: String
    var subtitle: String?
    /// "lbs" or "kg".
    var weightUnit: String
    var exercises: [WatchExercise]
    var startedAt: Date?
    var endedAt: Date?
    var activeCalories: Double?
    var averageHeartRate: Double?
    /// The phone's own encoding of the workout. Opaque to the watch, which returns it untouched.
    var phonePayload: Data

    func encoded() throws -> Data { try JSONEncoder().encode(self) }

    static func decode(_ data: Data) throws -> WatchSession {
        try JSONDecoder().decode(WatchSession.self, from: data)
    }
}

struct WatchExercise: Codable, Equatable, Identifiable {
    /// Matches `WorkoutExercise.id`.
    var id: UUID
    var name: String
    /// e.g. "3 sets × 8–12 reps · 2 RIR".
    var target: String
    var note: String?
    /// No external load by default; a weight of zero means bodyweight rather than "not chosen".
    var isBodyweight: Bool
    /// How far one Digital Crown detent moves the weight.
    var weightStep: Double
    var sets: [WatchSet]
}

struct WatchSet: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case warmup, working, drop, restPause, timed
    }

    /// Matches `ExerciseSet.id`.
    var id: UUID
    var kind: Kind
    /// e.g. "Warm-up", "Set 2", "Drop set 3".
    var label: String
    var restSeconds: Int
    /// One step for a plain set; one per drop or mini-set otherwise.
    var steps: [WatchStep]

    var isLogged: Bool { steps.allSatisfy(\.isLogged) }
    var isStarted: Bool { steps.contains(where: \.isLogged) }
}

struct WatchStep: Codable, Equatable, Identifiable {
    /// Matches the set, drop entry or mini-set id on the phone.
    var id: UUID
    /// e.g. "Drop 1" or "Pause 2"; nil for plain sets.
    var label: String?
    var targetWeight: Double?
    var targetReps: Int?
    var targetSeconds: Int?
    var weight: Double?
    var reps: Int?
    var seconds: Int?
    var loggedAt: Date?
    /// Short pause before the next step of the same set (rest-pause); 0 for drop sets.
    var pauseAfterSeconds: Int

    var isLogged: Bool { loggedAt != nil }
}

/// Location of one step within a session.
struct WatchStepPosition: Codable, Hashable {
    var exercise: Int
    var set: Int
    var step: Int
}

// MARK: - Session Progress

extension WatchSession {
    func set(at position: WatchStepPosition) -> WatchSet {
        exercises[position.exercise].sets[position.set]
    }

    func step(at position: WatchStepPosition) -> WatchStep {
        set(at: position).steps[position.step]
    }

    /// The first unlogged step of an exercise, in set order.
    func nextPosition(inExercise exerciseIndex: Int) -> WatchStepPosition? {
        guard exercises.indices.contains(exerciseIndex) else { return nil }
        for (setIndex, set) in exercises[exerciseIndex].sets.enumerated() {
            if let stepIndex = set.steps.firstIndex(where: { !$0.isLogged }) {
                return WatchStepPosition(exercise: exerciseIndex, set: setIndex, step: stepIndex)
            }
        }
        return nil
    }

    /// The first unlogged step of the session, searching from `exerciseIndex` onward and then
    /// wrapping to earlier exercises that were skipped.
    func nextPosition(startingAt exerciseIndex: Int = 0) -> WatchStepPosition? {
        guard !exercises.isEmpty else { return nil }
        let start = min(max(exerciseIndex, 0), exercises.count - 1)
        let order = Array(start..<exercises.count) + Array(0..<start)
        return order.lazy.compactMap { nextPosition(inExercise: $0) }.first
    }

    /// Values to pre-fill when logging a step: the target, but carrying forward a weight the
    /// lifter already changed on an earlier set of the same exercise.
    func suggestedEntry(at position: WatchStepPosition) -> (weight: Double?, reps: Int?, seconds: Int?) {
        let set = set(at: position)
        let step = step(at: position)
        var weight = step.targetWeight

        if position.step > 0 {
            let previous = set.steps[position.step - 1]
            if set.kind == .restPause || step.targetWeight == nil {
                weight = previous.weight ?? previous.targetWeight ?? weight
            }
        } else if set.kind != .warmup,
                  let previous = exercises[position.exercise].sets[..<position.set]
                      .last(where: { $0.kind != .warmup && $0.steps.first?.isLogged == true })?.steps.first,
                  let logged = previous.weight, logged != previous.targetWeight {
            weight = logged
        }

        return (weight, step.targetReps, step.targetSeconds)
    }

    mutating func log(_ position: WatchStepPosition, weight: Double?, reps: Int?, seconds: Int?, at date: Date) {
        var step = step(at: position)
        step.weight = weight
        step.reps = reps
        step.seconds = seconds
        step.loggedAt = date
        exercises[position.exercise].sets[position.set].steps[position.step] = step
    }

    /// Seconds to rest after logging the step at `position`; 0 when the session has nothing left.
    func restAfter(_ position: WatchStepPosition) -> Int {
        let set = set(at: position)
        if set.steps.indices.contains(position.step + 1) {
            return set.steps[position.step].pauseAfterSeconds
        }
        var afterLogging = self
        afterLogging.exercises[position.exercise].sets[position.set].steps[position.step].loggedAt = .distantPast
        return afterLogging.isFinished ? 0 : set.restSeconds
    }

    var totalSetCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    var loggedSetCount: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.isLogged).count } }
    var hasLoggedWork: Bool { exercises.contains { $0.sets.contains(where: \.isStarted) } }
    var isFinished: Bool { nextPosition() == nil }
}

extension WatchExercise {
    var loggedSetCount: Int { sets.filter(\.isLogged).count }
    var isFinished: Bool { sets.allSatisfy(\.isLogged) }
}
