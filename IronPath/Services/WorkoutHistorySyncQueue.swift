import Foundation
import OSLog

// MARK: - Remote seam

/// What the remote copy of Workout History held when it was fetched.
struct WorkoutHistoryRemoteSnapshot {
    /// The document asset. nil when the record has none (only an older build has written it).
    var document: WorkoutHistoryDocument?
    /// The legacy `data` field: the workouts as one JSON array, written for older builds.
    var legacyWorkouts: [Workout]?
    /// Whatever the remote needs to save back over exactly this version.
    var token: Any?
}

enum WorkoutHistoryRemoteError: Error {
    /// The remote copy changed since the snapshot was fetched.
    case conflict
    /// Not signed in to iCloud.
    case notSignedIn
}

/// The one remote copy of Workout History. Production is a CloudKit record; tests use a fake.
@MainActor
protocol WorkoutHistoryRemote: AnyObject {
    /// nil when no remote copy exists yet.
    func fetch() async throws -> WorkoutHistoryRemoteSnapshot?

    /// Saves only if the remote copy is still `snapshot` (or still absent when `snapshot` is
    /// nil); throws `WorkoutHistoryRemoteError.conflict` otherwise. `legacyWorkoutsData` is the
    /// workouts as a JSON array for the legacy field, or nil when they are too large to keep it.
    func save(
        _ document: WorkoutHistoryDocument,
        legacyWorkoutsData: Data?,
        replacing snapshot: WorkoutHistoryRemoteSnapshot?
    ) async throws
}

// MARK: - Queue

/// Runs every sync of Workout History with the remote copy one at a time.
///
/// A sync fetches the remote copy, merges it with the local one, writes the result locally
/// when it differs, and saves it remotely when the remote lacks something. Uploads after a
/// save and restores on launch or foreground are the same operation. Requests made while a
/// sync runs are coalesced into one more sync that starts after it.
@MainActor
final class WorkoutHistorySyncQueue {
    /// Retries after a conflicting save, on top of the first attempt.
    static let maxConflictRetries = 3
    /// The legacy `data` field is written only while the workouts encode to fewer bytes than
    /// this, well under CloudKit's 1 MB record limit.
    static let legacyDataLimit = 900_000

    private let remote: any WorkoutHistoryRemote
    private let readLocal: () throws -> WorkoutHistoryDocument
    private let writeLocal: (WorkoutHistoryDocument) -> Void
    private let onMergedRemoteChanges: (_ added: Int) -> Void
    private let now: () -> Date

    private var worker: Task<Void, Never>?
    private var rerunRequested = false

    /// How many syncs have started, for tests.
    private(set) var syncCount = 0

    /// - Parameters:
    ///   - readLocal: throws when stored data cannot be decoded; the sync then does nothing.
    ///   - writeLocal: stores a merged document that differs from the local one.
    ///   - onMergedRemoteChanges: runs after `writeLocal`, with how many workouts the merge
    ///     added that the device did not have.
    init(
        remote: any WorkoutHistoryRemote,
        readLocal: @escaping () throws -> WorkoutHistoryDocument,
        writeLocal: @escaping (WorkoutHistoryDocument) -> Void,
        onMergedRemoteChanges: @escaping (_ added: Int) -> Void = { _ in },
        now: @escaping () -> Date = Date.init
    ) {
        self.remote = remote
        self.readLocal = readLocal
        self.writeLocal = writeLocal
        self.onMergedRemoteChanges = onMergedRemoteChanges
        self.now = now
    }

    /// Asks for a sync without waiting for it.
    func requestSync() {
        Task { await sync() }
    }

    /// Syncs and returns when it, and any sync requested meanwhile, has finished.
    func sync() async {
        if let worker {
            rerunRequested = true
            await worker.value
        } else {
            let task = Task { await self.drain() }
            worker = task
            await task.value
        }
    }

    private func drain() async {
        repeat {
            rerunRequested = false
            await syncOnce()
        } while rerunRequested
        worker = nil
    }

    private func syncOnce() async {
        syncCount += 1
        for attempt in 0...Self.maxConflictRetries {
            let snapshot: WorkoutHistoryRemoteSnapshot?
            do {
                snapshot = try await remote.fetch()
            } catch WorkoutHistoryRemoteError.notSignedIn {
                AppLogger.cloud.info("Workout history sync skipped: not signed in to iCloud")
                return
            } catch {
                AppLogger.cloud.error("Workout history fetch failed: \(error.localizedDescription)")
                return
            }

            // Read after the fetch, so a save made while it ran is part of this merge.
            let local: WorkoutHistoryDocument
            do {
                local = try readLocal()
            } catch {
                AppLogger.cloud.error("Workout history sync skipped: local history unreadable: \(error.localizedDescription)")
                return
            }

            let stamp = now()
            var remoteView = snapshot?.document ?? .empty
            if let legacy = snapshot?.legacyWorkouts {
                remoteView = WorkoutHistoryMerge.merge(
                    local: remoteView,
                    remote: WorkoutHistoryDocument(workouts: legacy),
                    now: stamp
                )
            }
            let merged = WorkoutHistoryMerge.merge(local: local, remote: remoteView, now: stamp)

            if merged != local {
                let known = Set(local.workouts.map(\.id))
                let added = merged.workouts.filter { !known.contains($0.id) }.count
                writeLocal(merged)
                onMergedRemoteChanges(added)
            }

            guard merged != (snapshot?.document ?? .empty) else { return }

            do {
                try await remote.save(merged, legacyWorkoutsData: Self.legacyData(for: merged), replacing: snapshot)
                return
            } catch WorkoutHistoryRemoteError.conflict {
                AppLogger.cloud.info("Workout history changed remotely during save (attempt \(attempt + 1))")
            } catch WorkoutHistoryRemoteError.notSignedIn {
                return
            } catch {
                AppLogger.cloud.error("Workout history save failed: \(error.localizedDescription)")
                return
            }
        }
        AppLogger.cloud.warning("Workout history upload gave up after \(Self.maxConflictRetries) retries; the next sync will try again")
    }

    private static func legacyData(for document: WorkoutHistoryDocument) -> Data? {
        guard let data = try? JSONEncoder().encode(document.workouts),
              data.count < legacyDataLimit else { return nil }
        return data
    }
}
