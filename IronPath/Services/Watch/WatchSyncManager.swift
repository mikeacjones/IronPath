import Foundation
import OSLog
import WatchConnectivity

/// Keeps the watch's copy of today's session current and saves workouts finished on the watch.
///
/// Today's session goes out through the WatchConnectivity application context (only the latest
/// value matters). Finished sessions come back as user-info transfers, which are queued and
/// delivered even if the phone app isn't running.
@MainActor
final class WatchSyncManager: NSObject {
    static let shared = WatchSyncManager(
        planManager: .shared,
        workoutData: WorkoutDataManager.shared,
        pending: PendingWorkoutManager.shared,
        active: ActiveWorkoutManager.shared,
        rounding: GymSettings.shared
    )

    private let planManager: TrainingPlanManager
    private let workoutData: WorkoutDataManaging
    private let pending: PendingWorkoutManaging
    private let active: ActiveWorkoutManaging
    private let rounding: LoadRounding

    private var session: WCSession?
    private var lastSentContext: WatchContext?
    private var publishTask: Task<Void, Never>?
    /// Plan workouts get new ids each time they're built; reuse one while its inputs are unchanged.
    private var cachedPlanWorkout: (key: String, workout: Workout)?

    init(
        planManager: TrainingPlanManager,
        workoutData: WorkoutDataManaging,
        pending: PendingWorkoutManaging,
        active: ActiveWorkoutManaging,
        rounding: LoadRounding
    ) {
        self.planManager = planManager
        self.workoutData = workoutData
        self.pending = pending
        self.active = active
        self.rounding = rounding
    }

    func start() {
        guard session == nil, WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
        observeChanges()
    }

    // MARK: - Phone → Watch

    /// What the watch should show right now.
    func makeContext(now: Date = Date()) -> WatchContext {
        if active.activeWorkout != nil {
            return WatchContext(status: .workoutOnPhone, session: nil, sentAt: now)
        }

        let workout: Workout
        if let queued = pending.pendingWorkout, !queued.exercises.isEmpty {
            workout = queued
        } else if let plan = planManager.plan {
            guard let slot = planManager.nextSlot else {
                return WatchContext(status: .mesocycleComplete, session: nil, sentAt: now)
            }
            let key = "\(plan.hashValue)-\(slot.week)-\(slot.day)-\(workoutData.getWorkoutHistory().count)"
            if let cached = cachedPlanWorkout, cached.key == key {
                workout = cached.workout
            } else if let built = planManager.workout(for: slot) {
                cachedPlanWorkout = (key, built)
                workout = built
            } else {
                return WatchContext(status: .noPlan, session: nil, sentAt: now)
            }
        } else {
            return WatchContext(status: .noPlan, session: nil, sentAt: now)
        }

        do {
            let session = try WatchSessionMapper.session(for: workout, rounding: rounding)
            return WatchContext(status: .ready, session: session, sentAt: now)
        } catch {
            AppLogger.watch.error("Couldn't prepare the watch session", error: error)
            return WatchContext(status: .noPlan, session: nil, sentAt: now)
        }
    }

    private func observeChanges() {
        withObservationTracking {
            _ = active.activeWorkout?.id
            _ = pending.pendingWorkout
            _ = planManager.plan
            _ = workoutData.getWorkoutHistory().count
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeChanges()
                self?.schedulePublish()
            }
        }
    }

    /// Coalesces bursts of changes (e.g. editing a pending workout) into one send.
    func schedulePublish() {
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.publish()
        }
    }

    private func publish(force: Bool = false) {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let context = makeContext()
        var comparable = context
        comparable.sentAt = lastSentContext?.sentAt ?? context.sentAt
        guard force || comparable != lastSentContext else { return }

        do {
            try session.updateApplicationContext([WatchMessageKey.context: try context.encoded()])
            lastSentContext = context
        } catch {
            AppLogger.watch.error("Couldn't update the watch context", error: error)
        }
    }

    // MARK: - Watch → Phone

    /// Saves a finished watch session to history. Returns the saved workout, or nil when the
    /// result was a duplicate, unreadable, or had nothing logged.
    @discardableResult
    func receiveResult(_ data: Data) -> Workout? {
        let workout: Workout
        do {
            workout = try WatchSessionMapper.workout(from: WatchSession.decode(data))
        } catch {
            AppLogger.watch.error("Couldn't read a workout from the watch", error: error)
            return nil
        }

        guard !workoutData.getWorkoutHistory().contains(where: { $0.id == workout.id }) else {
            AppLogger.watch.info("Ignored a watch workout that's already saved")
            return nil
        }
        let logged = workout.trimmedToLoggedWork()
        guard !logged.exercises.isEmpty else {
            AppLogger.watch.info("Ignored a watch workout with nothing logged")
            return nil
        }

        workoutData.saveWorkout(logged)
        if let queued = pending.pendingWorkout,
           queued.id == workout.id || (queued.programSession != nil && queued.programSession == workout.programSession) {
            pending.clearPendingWorkout()
        }
        AppLogger.watch.info("Saved \(logged.name, privacy: .public) from the watch")
        schedulePublish()
        return logged
    }
}

// MARK: - WCSessionDelegate

extension WatchSyncManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let failure = error?.localizedDescription
        Task { @MainActor in
            if let failure { AppLogger.watch.error("Watch session activation failed: \(failure, privacy: .public)") }
            self.publish(force: true)
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.publish(force: true) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchMessageKey.result] as? Data else { return }
        Task { @MainActor in self.receiveResult(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler([:])
        guard let data = message[WatchMessageKey.result] as? Data else { return }
        Task { @MainActor in self.receiveResult(data) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
