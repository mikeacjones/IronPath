import Foundation
import WatchKit

/// Watch app state: the latest session from the phone, the workout in progress, and the rest timer.
/// Both sessions are persisted so a relaunch mid-workout picks up where it left off.
@Observable
@MainActor
final class WatchWorkoutStore {
    private(set) var context: WatchContext?
    private(set) var session: WatchSession?
    private(set) var restEndsAt: Date?
    private(set) var restDuration: Int = 0
    private(set) var lastLogged: WatchStepPosition?
    /// Id of the last workout sent to the phone, so it isn't offered again before the phone replies.
    private(set) var lastFinishedID: UUID?

    let tracker = WorkoutTracker()
    @ObservationIgnored private var connector: PhoneConnector?
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let context = "watch.context"
        static let session = "watch.session"
        static let lastFinished = "watch.lastFinishedID"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        context = defaults.data(forKey: Key.context).flatMap { try? WatchContext.decode($0) }
        session = defaults.data(forKey: Key.session).flatMap { try? WatchSession.decode($0) }
        lastFinishedID = defaults.string(forKey: Key.lastFinished).flatMap(UUID.init)
    }

    func activate() {
        let connector = PhoneConnector { [weak self] context in self?.receive(context) }
        connector.activate()
        self.connector = connector
        if session != nil {
            Task { await tracker.recover() }
        }
    }

    // MARK: - Phone context

    private func receive(_ context: WatchContext) {
        if let current = self.context, current.sentAt > context.sentAt { return }
        self.context = context
        defaults.set(try? context.encoded(), forKey: Key.context)
    }

    /// Today's session, unless it's the one just sent to the phone.
    var plannedSession: WatchSession? {
        guard context?.status == .ready, let planned = context?.session, planned.id != lastFinishedID else { return nil }
        return planned
    }

    var isWaitingForPhone: Bool {
        context?.session?.id != nil && context?.session?.id == lastFinishedID
    }

    // MARK: - Workout

    func start() {
        guard session == nil, var planned = plannedSession else { return }
        let now = Date()
        planned.startedAt = now
        session = planned
        persist()
        Task { await tracker.start(at: now) }
    }

    func log(_ position: WatchStepPosition, weight: Double?, reps: Int?, seconds: Int?) {
        guard session != nil else { return }
        session?.log(position, weight: weight, reps: reps, seconds: seconds, at: Date())
        lastLogged = position
        persist()
        if let rest = session?.restAfter(position), rest > 0 {
            startRest(seconds: rest)
        }
        WKInterfaceDevice.current().play(.success)
    }

    /// Ends the workout. Logged work is saved to Health and sent to the phone; `save: false`
    /// throws the whole workout away.
    func finish(save: Bool) async {
        guard var finished = session else { return }
        skipRest()
        let now = Date()
        let summary = await tracker.end(at: now, save: save && finished.hasLoggedWork)

        if save && finished.hasLoggedWork {
            finished.endedAt = now
            finished.activeCalories = summary.activeCalories
            finished.averageHeartRate = summary.averageHeartRate
            connector?.send(finished)
            lastFinishedID = finished.id
            defaults.set(finished.id.uuidString, forKey: Key.lastFinished)
        }
        session = nil
        persist()
    }

    private func persist() {
        defaults.set(session.flatMap { try? $0.encoded() }, forKey: Key.session)
    }

    // MARK: - Rest timer

    var isResting: Bool { restEndsAt != nil }

    func startRest(seconds: Int) {
        restDuration = seconds
        restEndsAt = Date().addingTimeInterval(TimeInterval(seconds))
        scheduleRestEnd()
    }

    func extendRest(by seconds: Int) {
        guard let end = restEndsAt else { return }
        restDuration += seconds
        restEndsAt = end.addingTimeInterval(TimeInterval(seconds))
        scheduleRestEnd()
    }

    func skipRest() {
        restTask?.cancel()
        restEndsAt = nil
    }

    private func scheduleRestEnd() {
        restTask?.cancel()
        guard let end = restEndsAt else { return }
        restTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            WKInterfaceDevice.current().play(.notification)
            self?.restEndsAt = nil
        }
    }
}
