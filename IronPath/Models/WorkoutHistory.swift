import Foundation
import OSLog

// MARK: - Workout History

/// The lifter's saved workouts and what is derived from them: suggested weights, personal
/// records and statistics.
///
/// Built once at the composition root; views read it with `@Environment(WorkoutHistory.self)`
/// and observe `workouts`, so history restored from iCloud appears without reopening a screen.
///
/// `workouts` is decoded once, kept in memory, sorted by date and equal to what storage holds.
/// Every mutation writes through before returning, as one storage write. When stored history
/// exists but cannot be decoded, `workouts` is empty, `isWritable` is false and every mutation
/// is a logged no-op, so an unreadable history is never overwritten. Nothing throws.
///
/// History is not capped: it holds every workout saved. Each save and update stamps the
/// workout's `modifiedAt` from the injected clock, which is what iCloud sync merges on.
@Observable
@MainActor
final class WorkoutHistory {
    /// Every saved workout, most recent first (`completedAt ?? createdAt`). Observed.
    private(set) var workouts: [Workout]

    /// False when stored history exists but could not be decoded; all writes are then refused.
    private(set) var isWritable: Bool

    @ObservationIgnored private let storage: any WorkoutHistoryStorage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar

    init(
        storage: any WorkoutHistoryStorage,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.storage = storage
        self.now = now
        self.calendar = calendar
        let loaded = Self.read(storage)
        self.workouts = loaded.workouts
        self.isWritable = loaded.isWritable
        storage.onWorkoutHistoryReplaced { [weak self] in
            self?.reloadAfterReplacement()
        }
    }

    /// History held in memory only, for tests and previews.
    static func inMemory(
        _ workouts: [Workout] = [],
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) -> WorkoutHistory {
        WorkoutHistory(storage: InMemoryWorkoutHistoryStorage(workouts), now: now, calendar: calendar)
    }

    // MARK: - Editing

    /// Saves a workout. A workout whose id is already saved is ignored.
    func save(_ workout: Workout) {
        save(contentsOf: [workout])
    }

    /// Saves many workouts with one storage write. Ids already saved, and repeats within
    /// `workouts`, are ignored. Each added workout is stamped with the current time as its
    /// `modifiedAt`, so a back-dated or imported workout is not mistaken for old data by a
    /// later "clear all data" merge.
    func save(contentsOf workouts: [Workout]) {
        guard canWrite("save") else { return }
        var known = Set(self.workouts.map(\.id))
        let stamp = now()
        let added = workouts.filter { known.insert($0.id).inserted }.map { workout -> Workout in
            var stamped = workout
            stamped.modifiedAt = stamp
            return stamped
        }
        guard !added.isEmpty else { return }
        self.workouts.append(contentsOf: added)
        commit()
    }

    /// Replaces the saved workout with the same id and stamps its `modifiedAt` with the current
    /// time. An unknown id does nothing.
    func update(_ workout: Workout) {
        guard canWrite("update"),
              let index = workouts.firstIndex(where: { $0.id == workout.id }) else { return }
        var stamped = workout
        stamped.modifiedAt = now()
        workouts[index] = stamped
        commit()
    }

    /// Removes a workout. An unknown id does nothing.
    func delete(_ id: Workout.ID) {
        guard canWrite("delete"), workouts.contains(where: { $0.id == id }) else { return }
        workouts.removeAll { $0.id == id }
        commit()
    }

    // MARK: - Sessions

    /// Most recent first; only sessions with a completed set. Exercise names match
    /// case-insensitively. Deload workouts are left out unless `includingDeloads`.
    func sessions(
        of exerciseName: String,
        limit: Int = 5,
        includingDeloads: Bool = false
    ) -> [ExerciseSession] {
        guard limit > 0 else { return [] }
        let key = Self.key(exerciseName)
        var found: [ExerciseSession] = []
        for workout in workouts where includingDeloads || !workout.isDeload {
            for entry in workout.exercises where Self.key(entry.exercise.name) == key {
                let completed = entry.sets.filter(\.isCompleted)
                guard !completed.isEmpty else { continue }
                found.append(ExerciseSession(
                    date: workout.historyDate,
                    sets: completed,
                    unit: workout.weightUnit,
                    isDeload: workout.isDeload
                ))
                if found.count == limit { return found }
            }
        }
        return found
    }

    // MARK: - Suggested weight

    /// The average completed working weight of the latest non-deload session that has one,
    /// plus 2.5%, in `load.unit`, rounded to a weight loadable on `equipment`. nil when there
    /// is no such session. Warm-up sets and sets without a weight are not counted.
    func suggestedWeight(
        for exerciseName: String,
        on equipment: Equipment,
        load: EquipmentLoad
    ) -> Double? {
        for session in sessions(of: exerciseName, limit: .max) {
            let weights = session.sets
                .filter { $0.setType != .warmup }
                .compactMap { $0.weight }
                .map { WeightUnit.convert($0, from: session.unit, to: load.unit) }
            guard !weights.isEmpty else { continue }
            let average = weights.reduce(0, +) / Double(weights.count)
            return load.on(equipment, exercise: exerciseName).nearest(to: average * 1.025)
        }
        return nil
    }

    // MARK: - Personal records

    /// One weight record per exercise across the whole history, heaviest first, in `unit`.
    func personalRecords(in unit: WeightUnit) -> [PersonalRecord] {
        var best: [String: PersonalRecord] = [:]
        // Oldest first, so a later equal lift does not take the record's date.
        for workout in workouts.reversed() where !workout.isDeload {
            for entry in workout.exercises {
                guard let effort = Self.effort(of: entry, in: workout, unit: unit) else { continue }
                let key = Self.key(entry.exercise.name)
                if let current = best[key], current.value >= effort.weight { continue }
                best[key] = PersonalRecord(
                    exerciseName: entry.exercise.name,
                    kind: .weight,
                    value: effort.weight,
                    previous: nil,
                    reps: effort.reps,
                    date: effort.date
                )
            }
        }
        return best.values.sorted {
            $0.value != $1.value ? $0.value > $1.value : $0.exerciseName < $1.exerciseName
        }
    }

    /// The records `workout` sets against every other non-deload workout, in the workout's
    /// unit. A deload workout sets none. A first-time exercise gets a weight record and no
    /// volume record.
    func personalRecords(setBy workout: Workout) -> [PersonalRecord] {
        guard !workout.isDeload else { return [] }
        let unit = workout.weightUnit
        let others = workouts.filter { !$0.isDeload && $0.id != workout.id }
        var records: [PersonalRecord] = []

        for entry in workout.exercises {
            guard let effort = Self.effort(of: entry, in: workout, unit: unit) else { continue }
            let key = Self.key(entry.exercise.name)
            let past = others.flatMap { other in
                other.exercises
                    .filter { Self.key($0.exercise.name) == key }
                    .compactMap { Self.effort(of: $0, in: other, unit: unit) }
            }

            let previousWeight = past.map(\.weight).max()
            if previousWeight == nil || effort.weight > previousWeight! {
                records.append(PersonalRecord(
                    exerciseName: entry.exercise.name,
                    kind: .weight,
                    value: effort.weight,
                    previous: previousWeight,
                    reps: effort.reps,
                    date: effort.date
                ))
            }

            if let previousVolume = past.map(\.volume).max(), effort.volume > previousVolume {
                records.append(PersonalRecord(
                    exerciseName: entry.exercise.name,
                    kind: .volume,
                    value: effort.volume,
                    previous: previousVolume,
                    reps: nil,
                    date: effort.date
                ))
            }
        }
        return records
    }

    // MARK: - Statistics

    /// Totals over completed workouts, with volume in `unit`. "This week" runs from the start
    /// of the calendar week containing the injected clock's now.
    func statistics(in unit: WeightUnit) -> WorkoutStats {
        let completed = workouts.filter(\.isCompleted)
        let totalVolume = completed.reduce(0.0) {
            $0 + WeightUnit.convert($1.totalVolume, from: $1.weightUnit, to: unit)
        }
        let current = now()
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: current)?.start
            ?? current.addingTimeInterval(-7 * 24 * 60 * 60)
        let thisWeek = completed.filter { ($0.completedAt ?? .distantPast) >= weekStart }
        let durations = completed.compactMap(\.duration)
        let averageDuration = durations.isEmpty ? 0 : durations.reduce(0, +) / Double(durations.count)

        return WorkoutStats(
            totalWorkouts: completed.count,
            totalVolume: totalVolume,
            workoutsThisWeek: thisWeek.count,
            averageWorkoutDuration: averageDuration,
            weightUnit: unit
        )
    }

    // MARK: - Private

    private func canWrite(_ operation: String) -> Bool {
        guard isWritable else {
            AppLogger.persistence.error("Refusing to \(operation) workout history: stored history could not be read")
            return false
        }
        return true
    }

    /// Sorts and writes the whole list. Storage keeps oldest first, the order it has always
    /// held. Storage works out which workouts disappeared since its last write, so deletions
    /// reach other devices.
    private func commit() {
        workouts = Self.sorted(workouts)
        storage.saveWorkoutHistory(Array(workouts.reversed()))
    }

    /// Takes what storage now holds, without writing it back.
    private func reloadAfterReplacement() {
        let loaded = Self.read(storage)
        workouts = loaded.workouts
        isWritable = loaded.isWritable
    }

    private static func read(_ storage: any WorkoutHistoryStorage) -> (workouts: [Workout], isWritable: Bool) {
        do {
            return (sorted(try storage.loadWorkoutHistory()), true)
        } catch {
            AppLogger.persistence.error("Stored workout history could not be decoded: \(error.localizedDescription)")
            return ([], false)
        }
    }

    private static func sorted(_ workouts: [Workout]) -> [Workout] {
        workouts.sorted {
            $0.historyDate != $1.historyDate
                ? $0.historyDate > $1.historyDate
                : $0.id.uuidString < $1.id.uuidString
        }
    }

    private static func key(_ exerciseName: String) -> String {
        exerciseName.lowercased()
    }

    /// The best one exercise did in one workout, over completed sets with a weight, in `unit`.
    private struct Effort {
        let weight: Double
        let reps: Int?
        let date: Date
        let volume: Double
    }

    private static func effort(of entry: WorkoutExercise, in workout: Workout, unit: WeightUnit) -> Effort? {
        let weighted = entry.sets.compactMap { set -> (set: ExerciseSet, weight: Double)? in
            guard set.isCompleted, let weight = set.weight, weight > 0 else { return nil }
            return (set, weight)
        }
        guard let top = weighted.max(by: { $0.weight < $1.weight }) else { return nil }
        let volume = weighted.reduce(0) { $0 + $1.set.totalVolume } * entry.exercise.multiplier
        return Effort(
            weight: WeightUnit.convert(top.weight, from: workout.weightUnit, to: unit),
            reps: top.set.actualReps,
            date: top.set.completedAt ?? workout.historyDate,
            volume: WeightUnit.convert(volume, from: workout.weightUnit, to: unit)
        )
    }
}

private extension Workout {
    var historyDate: Date { completedAt ?? createdAt }
}

// MARK: - Value types

/// One exercise as done in one saved workout.
struct ExerciseSession: Equatable {
    let date: Date
    /// Completed sets only.
    let sets: [ExerciseSet]
    /// The unit the sets' weights are recorded in.
    let unit: WeightUnit
    let isDeload: Bool
}

/// A best lift. In `personalRecords(setBy:)`, `previous` is the best it replaced; in
/// `personalRecords(in:)` it is nil.
struct PersonalRecord: Identifiable, Equatable {
    enum Kind {
        /// The heaviest single set.
        case weight
        /// The best volume for the exercise in one workout.
        case volume

        var displayName: String {
            switch self {
            case .weight: return "Weight PR"
            case .volume: return "Volume PR"
            }
        }
    }

    let exerciseName: String
    let kind: Kind
    let value: Double
    let previous: Double?
    /// Reps of the record set, for weight records.
    let reps: Int?
    let date: Date

    var id: String { "\(exerciseName.lowercased())|\(kind)" }
}

struct WorkoutStats {
    let totalWorkouts: Int
    let totalVolume: Double
    let workoutsThisWeek: Int
    let averageWorkoutDuration: TimeInterval
    let weightUnit: WeightUnit
}

enum ExportFormat {
    case json
    case csv
}

// MARK: - Storage seam

/// Where Workout History is kept. Production is `CloudSyncManager`; tests and previews use
/// `InMemoryWorkoutHistoryStorage`.
@MainActor
protocol WorkoutHistoryStorage: AnyObject {
    /// Returns [] when nothing is stored. Throws only when stored data exists and cannot be decoded.
    func loadWorkoutHistory() throws -> [Workout]

    /// Replaces the stored history with `workouts`, oldest first. A workout that was stored
    /// and is missing from `workouts` has been deleted; storage that syncs between devices
    /// records that.
    func saveWorkoutHistory(_ workouts: [Workout])

    /// `handler` runs after something other than `WorkoutHistory` replaced the stored history:
    /// an iCloud restore or clearing all data. Setting it again replaces the previous handler.
    func onWorkoutHistoryReplaced(_ handler: @escaping @MainActor () -> Void)
}

/// Storage held in memory. `writeCount` and `stored` let tests see what was written.
@MainActor
final class InMemoryWorkoutHistoryStorage: WorkoutHistoryStorage {
    /// nil means nothing is stored.
    var stored: [Workout]?
    /// When set, `loadWorkoutHistory` throws it, as undecodable stored data would.
    var loadError: (any Error)?
    private(set) var writeCount = 0
    private var replacedHandler: (@MainActor () -> Void)?

    init(_ workouts: [Workout]? = nil) {
        self.stored = workouts
    }

    func loadWorkoutHistory() throws -> [Workout] {
        if let loadError { throw loadError }
        return stored ?? []
    }

    func saveWorkoutHistory(_ workouts: [Workout]) {
        stored = workouts
        writeCount += 1
    }

    func onWorkoutHistoryReplaced(_ handler: @escaping @MainActor () -> Void) {
        replacedHandler = handler
    }

    /// Replaces what is stored the way an iCloud restore does, then tells the subscriber.
    func replaceStoredHistory(with workouts: [Workout]?) {
        stored = workouts
        replacedHandler?()
    }
}
