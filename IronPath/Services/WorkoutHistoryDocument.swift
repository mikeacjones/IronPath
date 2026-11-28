import Foundation

// MARK: - Document

/// Everything Workout History stores and syncs: the workouts, which ones were deleted and
/// when, and when all data was last cleared. See docs/adr/0001-merge-workout-history-by-id.md.
///
/// Workouts are kept oldest first, ties broken by id, so equal documents compare equal.
struct WorkoutHistoryDocument: Codable, Equatable {
    var workouts: [Workout] = []
    /// When each deleted workout was deleted. A workout edited after that comes back.
    var deletions: [UUID: Date] = [:]
    /// All workouts last modified at or before this were cleared.
    var clearedAt: Date?

    static let empty = WorkoutHistoryDocument()

    var isEmpty: Bool {
        workouts.isEmpty && deletions.isEmpty && clearedAt == nil
    }

    /// The document after Workout History writes `list` over what this document holds.
    /// A stored workout missing from `list` was deleted at `now`. Workouts in `list` replace
    /// the stored ones as given.
    func replacingWorkouts(with list: [Workout], now: Date) -> WorkoutHistoryDocument {
        let kept = Set(list.map(\.id))
        var result = self
        for workout in workouts where !kept.contains(workout.id) {
            result.deletions[workout.id] = now
        }
        result.workouts = list
        return result.normalized()
    }

    /// The document after "clear all data" at `now`: no workouts, and every workout modified
    /// up to now is dropped wherever this document is merged.
    func cleared(at now: Date) -> WorkoutHistoryDocument {
        WorkoutHistoryDocument(workouts: [], deletions: deletions, clearedAt: now).normalized()
    }

    fileprivate func normalized() -> WorkoutHistoryDocument {
        var result = self
        result.workouts.sort {
            $0.historyDate != $1.historyDate
                ? $0.historyDate < $1.historyDate
                : $0.id.uuidString < $1.id.uuidString
        }
        return result
    }
}

private extension Workout {
    var historyDate: Date { completedAt ?? createdAt }
}

// MARK: - Merge

enum WorkoutHistoryMerge {
    /// Deletion entries older than this are dropped.
    static let deletionRetention: TimeInterval = 400 * 24 * 60 * 60

    /// Combines two copies of the history. Symmetric except that `local` wins a tie on
    /// `modifiedAt`.
    ///
    /// - Workouts are the union by id; the later `modifiedAt` (see `effectiveModifiedAt`) wins.
    /// - A deletion removes the workout when `deletedAt >= modifiedAt`, so an edit made after
    ///   the delete keeps the workout.
    /// - `clearedAt` is the later of the two; workouts modified at or before it are dropped.
    /// - Deletion entries older than `deletionRetention` before `now` are pruned.
    static func merge(
        local: WorkoutHistoryDocument,
        remote: WorkoutHistoryDocument,
        now: Date
    ) -> WorkoutHistoryDocument {
        var byID: [UUID: Workout] = [:]
        for workout in remote.workouts {
            byID[workout.id] = workout
        }
        for workout in local.workouts {
            if let other = byID[workout.id], other.effectiveModifiedAt > workout.effectiveModifiedAt {
                continue
            }
            byID[workout.id] = workout
        }

        var deletions = local.deletions
        for (id, date) in remote.deletions where date > (deletions[id] ?? .distantPast) {
            deletions[id] = date
        }

        let clearedAt = [local.clearedAt, remote.clearedAt].compactMap { $0 }.max()

        let survivors = byID.values.filter { workout in
            if let deletedAt = deletions[workout.id], deletedAt >= workout.effectiveModifiedAt {
                return false
            }
            if let clearedAt, workout.effectiveModifiedAt <= clearedAt {
                return false
            }
            return true
        }

        let cutoff = now.addingTimeInterval(-deletionRetention)
        deletions = deletions.filter { $0.value >= cutoff }

        return WorkoutHistoryDocument(workouts: survivors, deletions: deletions, clearedAt: clearedAt)
            .normalized()
    }
}

// MARK: - Local store

/// Where the document lives on the device, and the migration from the old array.
///
/// The old `workout_history` key (a JSON array of workouts) is read when the document key is
/// absent. The document is written first and read back; only then is the old key removed, so
/// a failure at any step leaves the old data in place.
struct WorkoutHistoryLocalStore {
    static let documentKey = "workout_history_document"
    static let legacyKey = "workout_history"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Returns an empty document when nothing is stored. Throws when stored data exists and
    /// cannot be decoded.
    func load() throws -> WorkoutHistoryDocument {
        if let data = defaults.data(forKey: Self.documentKey) {
            return try JSONDecoder().decode(WorkoutHistoryDocument.self, from: data)
        }
        guard let legacy = defaults.data(forKey: Self.legacyKey) else { return .empty }
        let workouts = try JSONDecoder().decode([Workout].self, from: legacy)
        let migrated = WorkoutHistoryDocument(workouts: workouts).normalized()
        if save(migrated) {
            defaults.removeObject(forKey: Self.legacyKey)
        }
        return migrated
    }

    /// Writes the document and reports whether it reads back equal.
    @discardableResult
    func save(_ document: WorkoutHistoryDocument) -> Bool {
        guard let data = try? JSONEncoder().encode(document) else { return false }
        defaults.set(data, forKey: Self.documentKey)
        guard let stored = defaults.data(forKey: Self.documentKey),
              let decoded = try? JSONDecoder().decode(WorkoutHistoryDocument.self, from: stored) else {
            return false
        }
        return decoded == document
    }
}
