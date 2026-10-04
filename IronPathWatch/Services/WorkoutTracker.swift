import Foundation
import HealthKit

/// Runs the HealthKit strength-training session: keeps the app alive during the workout,
/// streams heart rate and active energy, and saves the workout to Health when it ends.
@Observable
@MainActor
final class WorkoutTracker: NSObject {
    struct Summary {
        var activeCalories: Double?
        var averageHeartRate: Double?
    }

    private(set) var heartRate: Double?
    private(set) var activeCalories: Double = 0
    private(set) var isRunning = false

    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?

    private static let heartRateType = HKQuantityType(.heartRate)
    private static let energyType = HKQuantityType(.activeEnergyBurned)
    private static let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await healthStore.requestAuthorization(
            toShare: [HKQuantityType.workoutType(), Self.energyType, Self.heartRateType],
            read: [Self.heartRateType, Self.energyType]
        )
    }

    func start(at date: Date) async {
        guard HKHealthStore.isHealthDataAvailable(), session == nil else { return }
        await requestAuthorization()

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor

        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            attach(session)
            session.startActivity(with: date)
            try await session.associatedWorkoutBuilder().beginCollection(at: date)
            isRunning = true
        } catch {
            session = nil
            builder = nil
        }
    }

    /// Reattaches to a session that was running when the app was terminated.
    func recover() async {
        guard session == nil, let recovered = try? await healthStore.recoverActiveWorkoutSession() else { return }
        attach(recovered)
        isRunning = true
    }

    /// Ends the session and saves it to Health. Pass `save: false` to discard it.
    func end(at date: Date, save: Bool = true) async -> Summary {
        guard let session, let builder else { return Summary() }
        session.end()
        let summary = Summary(
            activeCalories: activeCalories > 0 ? activeCalories : nil,
            averageHeartRate: builder.statistics(for: Self.heartRateType)?.averageQuantity()?.doubleValue(for: Self.beatsPerMinute)
        )
        do {
            try await builder.endCollection(at: date)
            if save {
                _ = try await builder.finishWorkout()
            } else {
                builder.discardWorkout()
            }
        } catch {
            builder.discardWorkout()
        }
        self.session = nil
        self.builder = nil
        isRunning = false
        heartRate = nil
        activeCalories = 0
        return summary
    }

    private func attach(_ session: HKWorkoutSession) {
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: session.workoutConfiguration)
        builder.delegate = self
        session.delegate = self
        self.session = session
        self.builder = builder
    }

    private func refresh(from builder: HKLiveWorkoutBuilder) {
        if let bpm = builder.statistics(for: Self.heartRateType)?.mostRecentQuantity()?.doubleValue(for: Self.beatsPerMinute) {
            heartRate = bpm
        }
        if let kcal = builder.statistics(for: Self.energyType)?.sumQuantity()?.doubleValue(for: .kilocalorie()) {
            activeCalories = kcal
        }
    }
}

extension WorkoutTracker: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}
}

extension WorkoutTracker: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in self.refresh(from: workoutBuilder) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
