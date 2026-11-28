import XCTest
@testable import IronPath

/// A `ModelTransport` that plays back a queue of replies and failures and records every
/// request it receives. Running out of steps fails the test.
actor ScriptedTransport: ModelTransport {
    enum Step {
        case reply(ModelReply)
        case failure(TransportError)
        /// Suspends until the calling task is cancelled.
        case hang
    }

    private var steps: [Step]
    private(set) var requests: [ModelRequest] = []

    init(_ steps: [Step]) {
        self.steps = steps
    }

    func send(_ request: ModelRequest) async throws -> ModelReply {
        requests.append(request)

        guard !steps.isEmpty else {
            XCTFail("ScriptedTransport received request \(requests.count) but its script is empty")
            throw TransportError.unreachable("script exhausted")
        }

        switch steps.removeFirst() {
        case .reply(let reply):
            return reply
        case .failure(let error):
            throw error
        case .hang:
            try await Task.sleep(for: .seconds(3600))
            throw CancellationError()
        }
    }

    // MARK: - Building replies

    static func calls(_ calls: ModelToolCall...) -> Step {
        .reply(ModelReply(text: nil, toolCalls: calls, stop: .toolUse))
    }

    static func text(_ text: String) -> Step {
        .reply(ModelReply(text: text, toolCalls: [], stop: .endTurn))
    }
}

/// A clock that never advances. Sleeps return immediately, except that when `parksLongSleeps`
/// is set a sleep of a minute or more waits until cancelled, so the run's 180 second
/// deadline does not fire in tests that are not about the deadline.
final class TestClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    let parksLongSleeps: Bool
    private let lock = NSLock()
    private var recorded: [Duration] = []

    init(parksLongSleeps: Bool = true) {
        self.parksLongSleeps = parksLongSleeps
    }

    var now: Instant { Instant(offset: .zero) }
    var minimumResolution: Duration { .zero }

    /// Every duration passed to `sleep`, in order.
    var sleeps: [Duration] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        lock.lock()
        recorded.append(deadline.offset)
        lock.unlock()

        try Task.checkCancellation()
        if parksLongSleeps && deadline.offset >= .seconds(60) {
            try await Task.sleep(for: .seconds(3600))
        }
    }
}

extension WorkoutAI {
    /// A `WorkoutAI` whose transport is `transport` and whose lifter, gym, history and settings
    /// are the given values.
    @MainActor
    static func scripted(
        _ transport: ScriptedTransport,
        lifter: UserProfile? = TestData.sampleUserProfile,
        history: [Workout] = [],
        summariesEnabled: Bool = true,
        connected: Bool = true,
        log: @escaping @MainActor (APILogEntry) -> Void = { _ in }
    ) -> WorkoutAI {
        WorkoutAI(environment: Environment(
            lifter: { lifter },
            gym: { GymProfile.defaultProfile },
            history: { WorkoutHistory.inMemory(history) },
            connection: { connected ? (.openai, "test-model", "test-key") : nil },
            summariesEnabled: { summariesEnabled },
            transport: { _ in transport },
            log: log,
            clock: TestClock()
        ))
    }
}
