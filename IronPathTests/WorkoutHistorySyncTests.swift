import Foundation
import XCTest
@testable import IronPath

// MARK: - Fixtures

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

private func at(_ days: Double) -> Date {
    t0.addingTimeInterval(days * 86_400)
}

private func workout(
    _ name: String,
    id: UUID = UUID(),
    done: Date,
    modified: Date? = nil
) -> Workout {
    Workout(
        id: id,
        name: name,
        createdAt: done,
        completedAt: done,
        modifiedAt: modified
    )
}

private func document(
    _ workouts: [Workout] = [],
    deletions: [UUID: Date] = [:],
    clearedAt: Date? = nil
) -> WorkoutHistoryDocument {
    WorkoutHistoryDocument(workouts: workouts, deletions: deletions, clearedAt: clearedAt)
}

private func names(_ document: WorkoutHistoryDocument) -> [String] {
    document.workouts.map(\.name)
}

// MARK: - Merge

final class WorkoutHistoryMergeTests: XCTestCase {
    private let now = at(100)

    private func merge(_ local: WorkoutHistoryDocument, _ remote: WorkoutHistoryDocument) -> WorkoutHistoryDocument {
        WorkoutHistoryMerge.merge(local: local, remote: remote, now: now)
    }

    func testUnionKeepsWorkoutsFromBothSides() {
        let result = merge(
            document([workout("Local", done: at(2))]),
            document([workout("Remote", done: at(1))])
        )

        XCTAssertEqual(names(result), ["Remote", "Local"])
    }

    func testTwoDeviceScenarioKeepsBothWorkouts() {
        // Device A logs a workout offline at T1. Device B logs one and uploads at T2.
        // When A launches, it must keep its own workout and receive B's.
        let a = workout("From A", done: at(1))
        let b = workout("From B", done: at(2))

        let result = merge(document([a]), document([b]))

        XCTAssertEqual(Set(names(result)), ["From A", "From B"])
    }

    func testLaterModifiedAtWins() {
        let id = UUID()
        let older = workout("Older", id: id, done: at(1), modified: at(5))
        let newer = workout("Newer", id: id, done: at(1), modified: at(6))

        XCTAssertEqual(names(merge(document([older]), document([newer]))), ["Newer"])
        XCTAssertEqual(names(merge(document([newer]), document([older]))), ["Newer"])
    }

    func testLocalWinsATie() {
        let id = UUID()
        let local = workout("Local", id: id, done: at(1), modified: at(5))
        let remote = workout("Remote", id: id, done: at(1), modified: at(5))

        XCTAssertEqual(names(merge(document([local]), document([remote]))), ["Local"])
    }

    func testMissingModifiedAtIsReadAsCompletedAt() {
        let id = UUID()
        let unstamped = workout("Unstamped", id: id, done: at(3))
        let stamped = workout("Stamped", id: id, done: at(3), modified: at(4))

        XCTAssertEqual(names(merge(document([unstamped]), document([stamped]))), ["Stamped"])
        XCTAssertEqual(unstamped.effectiveModifiedAt, at(3))
    }

    func testDeletionRemovesAWorkoutTheOtherSideStillHas() {
        let doomed = workout("Doomed", done: at(1))
        let kept = workout("Kept", done: at(2))

        let result = merge(
            document([kept], deletions: [doomed.id: at(10)]),
            document([doomed, kept])
        )

        XCTAssertEqual(names(result), ["Kept"])
        XCTAssertEqual(result.deletions[doomed.id], at(10))
    }

    func testDeletionAtTheSameInstantAsTheEditWins() {
        let w = workout("Tie", done: at(1), modified: at(10))

        let result = merge(document(deletions: [w.id: at(10)]), document([w]))

        XCTAssertTrue(result.workouts.isEmpty)
    }

    func testEditAfterDeleteBringsTheWorkoutBack() {
        // Device A deletes at day 10. Device B edits the same workout at day 11 without
        // having seen the delete.
        let edited = workout("Edited later", done: at(1), modified: at(11))

        let result = merge(document(deletions: [edited.id: at(10)]), document([edited]))

        XCTAssertEqual(names(result), ["Edited later"])
    }

    func testDeletionDatesMergeToTheLaterOne() {
        let id = UUID()

        let result = merge(document(deletions: [id: at(5)]), document(deletions: [id: at(7)]))

        XCTAssertEqual(result.deletions[id], at(7))
    }

    func testClearedAtDropsWorkoutsModifiedAtOrBeforeIt() {
        let before = workout("Before", done: at(1))
        let atClear = workout("At clear", done: at(1), modified: at(10))
        let after = workout("After", done: at(1), modified: at(11))

        let result = merge(
            document(clearedAt: at(10)),
            document([before, atClear, after])
        )

        XCTAssertEqual(names(result), ["After"])
        XCTAssertEqual(result.clearedAt, at(10))
    }

    func testClearAllPropagatesToADeviceThatStillHasWorkouts() {
        let w = workout("Old", done: at(1))
        let cleared = document().cleared(at: at(20))

        // The device that cleared uploads; the other device merges it in.
        let onOtherDevice = merge(document([w]), cleared)

        XCTAssertTrue(onOtherDevice.workouts.isEmpty)
        XCTAssertEqual(onOtherDevice.clearedAt, at(20))
        // And the device that cleared does not get the workouts back from a stale copy.
        XCTAssertTrue(merge(cleared, document([w])).workouts.isEmpty)
    }

    func testClearedAtTakesTheLaterOfTheTwo() {
        XCTAssertEqual(merge(document(clearedAt: at(3)), document(clearedAt: at(9))).clearedAt, at(9))
        XCTAssertEqual(merge(document(clearedAt: at(9)), document(clearedAt: nil)).clearedAt, at(9))
        XCTAssertNil(merge(document(), document()).clearedAt)
    }

    func testDeletionsOlderThan400DaysArePruned() {
        let old = UUID()
        let recent = UUID()

        let result = merge(
            document(deletions: [old: now.addingTimeInterval(-401 * 86_400), recent: now.addingTimeInterval(-399 * 86_400)]),
            document()
        )

        XCTAssertNil(result.deletions[old])
        XCTAssertNotNil(result.deletions[recent])
    }

    func testMoreThanOneHundredWorkoutsAreKept() {
        let local = (0..<120).map { workout("L\($0)", done: at(Double($0))) }
        let remote = (0..<120).map { workout("R\($0)", done: at(Double($0))) }

        let result = merge(document(local), document(remote))

        XCTAssertEqual(result.workouts.count, 240)
    }

    func testMergeIsIdempotentAndOrdersOldestFirst() {
        let a = workout("A", done: at(3))
        let b = workout("B", done: at(1))

        let once = merge(document([a]), document([b]))

        XCTAssertEqual(names(once), ["B", "A"])
        XCTAssertEqual(merge(once, once), once)
    }

    // MARK: - Deriving deletions from a save

    func testReplacingWorkoutsRecordsAMissingWorkoutAsDeleted() {
        let kept = workout("Kept", done: at(1))
        let gone = workout("Gone", done: at(2))

        let result = document([kept, gone]).replacingWorkouts(with: [kept], now: at(9))

        XCTAssertEqual(names(result), ["Kept"])
        XCTAssertEqual(result.deletions, [gone.id: at(9)])
    }

    func testReplacingWorkoutsWithAnAddedWorkoutRecordsNoDeletion() {
        let existing = workout("Existing", done: at(1))
        let added = workout("Added", done: at(2))

        let result = document([existing]).replacingWorkouts(with: [existing, added], now: at(9))

        XCTAssertEqual(names(result), ["Existing", "Added"])
        XCTAssertTrue(result.deletions.isEmpty)
    }

    func testDeleteThenMergeWithStaleRemoteDoesNotResurrect() {
        let w = workout("W", done: at(1))
        let deleted = document([w]).replacingWorkouts(with: [], now: at(9))

        XCTAssertTrue(merge(deleted, document([w])).workouts.isEmpty)
    }
}

// MARK: - Local store and migration

final class WorkoutHistoryLocalStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "WorkoutHistoryLocalStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testNothingStoredLoadsAnEmptyDocument() throws {
        XCTAssertEqual(try WorkoutHistoryLocalStore(defaults: defaults).load(), .empty)
    }

    func testLegacyArrayMigratesToTheDocumentWithNothingLost() throws {
        let legacy = (0..<130).map { workout("W\($0)", done: at(Double($0))) }
        defaults.set(try JSONEncoder().encode(legacy), forKey: WorkoutHistoryLocalStore.legacyKey)
        let store = WorkoutHistoryLocalStore(defaults: defaults)

        let loaded = try store.load()

        XCTAssertEqual(Set(loaded.workouts.map(\.id)), Set(legacy.map(\.id)))
        XCTAssertEqual(loaded.workouts.count, 130)
        XCTAssertNotNil(defaults.data(forKey: WorkoutHistoryLocalStore.documentKey))
        XCTAssertNil(defaults.data(forKey: WorkoutHistoryLocalStore.legacyKey))
        // A second load reads the new key and returns the same thing.
        XCTAssertEqual(try store.load(), loaded)
    }

    func testLegacyKeyIsKeptWhenTheDocumentCannotBeWritten() throws {
        // A UserDefaults whose writes to the document key do not stick.
        final class DroppingDefaults: UserDefaults {
            override func set(_ value: Any?, forKey defaultName: String) {
                if defaultName == WorkoutHistoryLocalStore.documentKey { return }
                super.set(value, forKey: defaultName)
            }
        }
        let name = "Dropping-\(UUID().uuidString)"
        let dropping = try XCTUnwrap(DroppingDefaults(suiteName: name))
        defer { dropping.removePersistentDomain(forName: name) }
        let legacy = [workout("Only copy", done: at(1))]
        dropping.set(try JSONEncoder().encode(legacy), forKey: WorkoutHistoryLocalStore.legacyKey)

        let loaded = try WorkoutHistoryLocalStore(defaults: dropping).load()

        XCTAssertEqual(loaded.workouts.map(\.name), ["Only copy"])
        XCTAssertNotNil(dropping.data(forKey: WorkoutHistoryLocalStore.legacyKey))
    }

    func testUndecodableLegacyDataThrowsAndStaysInPlace() {
        defaults.set(Data("not json".utf8), forKey: WorkoutHistoryLocalStore.legacyKey)

        XCTAssertThrowsError(try WorkoutHistoryLocalStore(defaults: defaults).load())
        XCTAssertNotNil(defaults.data(forKey: WorkoutHistoryLocalStore.legacyKey))
    }

    func testDocumentRoundTripsDeletionsAndClearedAt() throws {
        let store = WorkoutHistoryLocalStore(defaults: defaults)
        let doc = document([workout("A", done: at(1), modified: at(2))], deletions: [UUID(): at(3)], clearedAt: at(4))

        XCTAssertTrue(store.save(doc))

        XCTAssertEqual(try store.load(), doc)
    }

    func testWorkoutsWithoutModifiedAtDecode() throws {
        let json = """
        {"id":"\(UUID().uuidString)","name":"Old","exercises":[],"createdAt":0,"notes":""}
        """
        let decoded = try JSONDecoder().decode(Workout.self, from: Data(json.utf8))

        XCTAssertNil(decoded.modifiedAt)
    }
}

// MARK: - Sync queue

@MainActor
private final class FakeRemote: WorkoutHistoryRemote {
    private final class Version {}

    struct Saved {
        let document: WorkoutHistoryDocument
        let legacyWorkoutsData: Data?
    }

    var document: WorkoutHistoryDocument?
    var legacyWorkouts: [Workout]?
    private var exists = false
    private var version = Version()

    var fetchCount = 0
    var saves: [Saved] = []
    var conflictsToInject = 0
    var fetchError: (any Error)?
    var saveError: (any Error)?
    /// Runs inside `save`, before the version check: another device writing at that moment.
    var beforeSave: (() -> Void)?
    /// Runs inside `fetch`, after reading: a local save made while the fetch is in flight.
    var duringFetch: (() -> Void)?

    init(document: WorkoutHistoryDocument? = nil, legacyWorkouts: [Workout]? = nil) {
        self.document = document
        self.legacyWorkouts = legacyWorkouts
        self.exists = document != nil || legacyWorkouts != nil
    }

    /// Another device saves.
    func otherDeviceSaves(_ doc: WorkoutHistoryDocument) {
        document = doc
        exists = true
        version = Version()
    }

    func fetch() async throws -> WorkoutHistoryRemoteSnapshot? {
        fetchCount += 1
        if let fetchError { throw fetchError }
        await Task.yield()
        let snapshot = exists
            ? WorkoutHistoryRemoteSnapshot(document: document, legacyWorkouts: legacyWorkouts, token: version)
            : nil
        duringFetch?()
        return snapshot
    }

    func save(
        _ document: WorkoutHistoryDocument,
        legacyWorkoutsData: Data?,
        replacing snapshot: WorkoutHistoryRemoteSnapshot?
    ) async throws {
        await Task.yield()
        if let saveError { throw saveError }
        beforeSave?()
        if conflictsToInject > 0 {
            conflictsToInject -= 1
            throw WorkoutHistoryRemoteError.conflict
        }
        let token = snapshot?.token as? Version
        guard (token == nil && !exists) || (token != nil && token === version) else {
            throw WorkoutHistoryRemoteError.conflict
        }
        self.document = document
        self.legacyWorkouts = legacyWorkoutsData.flatMap { try? JSONDecoder().decode([Workout].self, from: $0) }
        exists = true
        version = Version()
        saves.append(Saved(document: document, legacyWorkoutsData: legacyWorkoutsData))
    }
}

@MainActor
final class WorkoutHistorySyncQueueTests: XCTestCase {
    private var local = WorkoutHistoryDocument.empty
    private var localWrites = 0
    private var addedReports: [Int] = []

    private func makeQueue(_ remote: FakeRemote, unreadableLocal: Bool = false) -> WorkoutHistorySyncQueue {
        WorkoutHistorySyncQueue(
            remote: remote,
            readLocal: { [unowned self] in
                if unreadableLocal { throw CocoaError(.coderReadCorrupt) }
                return self.local
            },
            writeLocal: { [unowned self] in
                self.local = $0
                self.localWrites += 1
            },
            onMergedRemoteChanges: { [unowned self] in self.addedReports.append($0) },
            now: { at(100) }
        )
    }

    func testDeviceAOfflineThenDeviceBUploadedKeepsBothOnLaunch() async {
        let a = workout("From A", done: at(1))
        let b = workout("From B", done: at(2))
        local = document([a])
        let remote = FakeRemote(document: document([b]))

        await makeQueue(remote).sync()

        XCTAssertEqual(Set(names(local)), ["From A", "From B"])
        XCTAssertEqual(Set(names(remote.document ?? .empty)), ["From A", "From B"])
        XCTAssertEqual(addedReports, [1])
    }

    func testNothingToExchangeDoesNotWrite() async {
        let w = workout("Same", done: at(1))
        local = document([w])
        let remote = FakeRemote(document: document([w]))

        await makeQueue(remote).sync()

        XCTAssertEqual(localWrites, 0)
        XCTAssertTrue(remote.saves.isEmpty)
    }

    func testEmptyLocalAndNoRemoteRecordUploadsNothing() async {
        let remote = FakeRemote()

        await makeQueue(remote).sync()

        XCTAssertTrue(remote.saves.isEmpty)
    }

    func testFirstUploadCreatesTheRemoteRecord() async {
        local = document([workout("W", done: at(1))])
        let remote = FakeRemote()

        await makeQueue(remote).sync()

        XCTAssertEqual(remote.saves.count, 1)
        XCTAssertEqual(names(remote.document ?? .empty), ["W"])
    }

    func testLegacyDataIsWrittenWithTheDocument() async throws {
        local = document([workout("W", done: at(1))])
        let remote = FakeRemote()

        await makeQueue(remote).sync()

        let data = try XCTUnwrap(remote.saves.first?.legacyWorkoutsData)
        XCTAssertEqual(try JSONDecoder().decode([Workout].self, from: data).map(\.name), ["W"])
    }

    func testLegacyDataIsDroppedPastTheSizeLimit() async {
        let big = (0..<40).map { i -> Workout in
            var w = workout("W\(i)", done: at(Double(i)))
            w.notes = String(repeating: "x", count: 30_000)
            return w
        }
        local = document(big)
        let remote = FakeRemote()

        await makeQueue(remote).sync()

        XCTAssertEqual(remote.saves.count, 1)
        XCTAssertNil(remote.saves.first?.legacyWorkoutsData)
        XCTAssertEqual(remote.document?.workouts.count, 40)
    }

    func testLegacyDataIsMergedAsAnotherSource() async {
        let fromOldBuild = workout("From old build", done: at(2))
        let mine = workout("Mine", done: at(1))
        local = document([mine])
        let remote = FakeRemote(document: nil, legacyWorkouts: [fromOldBuild])

        await makeQueue(remote).sync()

        XCTAssertEqual(Set(names(local)), ["Mine", "From old build"])
        XCTAssertEqual(Set(names(remote.document ?? .empty)), ["Mine", "From old build"])
    }

    func testLegacyWorkoutDeletedAfterItsLastEditDoesNotComeBack() async {
        let w = workout("Deleted here", done: at(1))
        local = document(deletions: [w.id: at(10)])
        let remote = FakeRemote(document: nil, legacyWorkouts: [w])

        await makeQueue(remote).sync()

        XCTAssertTrue(local.workouts.isEmpty)
    }

    func testConflictMergesTheOtherDevicesWorkoutAndRetries() async {
        let mine = workout("Mine", done: at(1))
        let theirs = workout("Theirs", done: at(2))
        local = document([mine])
        let remote = FakeRemote(document: document())
        // Another device writes between our fetch and our save.
        var injected = false
        remote.beforeSave = {
            guard !injected else { return }
            injected = true
            remote.otherDeviceSaves(document([theirs]))
        }

        await makeQueue(remote).sync()

        XCTAssertEqual(Set(names(remote.document ?? .empty)), ["Mine", "Theirs"])
        XCTAssertEqual(Set(names(local)), ["Mine", "Theirs"])
        XCTAssertEqual(remote.fetchCount, 2)
    }

    func testGivesUpAfterThreeRetries() async {
        local = document([workout("Mine", done: at(1))])
        let remote = FakeRemote(document: document())
        remote.conflictsToInject = 100

        await makeQueue(remote).sync()

        // One attempt plus three retries.
        XCTAssertEqual(remote.fetchCount, 4)
        XCTAssertTrue(remote.saves.isEmpty)
        XCTAssertEqual(names(local), ["Mine"])
    }

    func testSucceedsOnTheLastRetry() async {
        local = document([workout("Mine", done: at(1))])
        let remote = FakeRemote(document: document())
        remote.conflictsToInject = 3

        await makeQueue(remote).sync()

        XCTAssertEqual(remote.fetchCount, 4)
        XCTAssertEqual(remote.saves.count, 1)
    }

    func testRequestsMadeWhileASyncRunsCoalesceIntoOneMoreSync() async {
        local = document([workout("Mine", done: at(1))])
        let remote = FakeRemote()
        let queue = makeQueue(remote)
        var requested = false
        remote.duringFetch = {
            guard !requested else { return }
            requested = true
            queue.requestSync()
            queue.requestSync()
            queue.requestSync()
        }

        await queue.sync()

        XCTAssertEqual(queue.syncCount, 2)
    }

    func testConcurrentCallersShareOneWorker() async {
        local = document([workout("Mine", done: at(1))])
        let remote = FakeRemote()
        let queue = makeQueue(remote)

        async let a: Void = queue.sync()
        async let b: Void = queue.sync()
        _ = await (a, b)

        XCTAssertEqual(remote.saves.count, 1)
        XCTAssertLessThanOrEqual(queue.syncCount, 2)
    }

    func testASaveMadeDuringTheFetchIsPartOfTheMerge() async {
        let late = workout("Late", done: at(3))
        let remote = FakeRemote(document: document([workout("Remote", done: at(1))]))
        remote.duringFetch = { [unowned self] in
            self.local = document([late])
        }

        await makeQueue(remote).sync()

        XCTAssertEqual(Set(names(remote.document ?? .empty)), ["Remote", "Late"])
    }

    func testUnreadableLocalHistoryIsNeverOverwritten() async {
        let remote = FakeRemote(document: document([workout("Remote", done: at(1))]))

        await makeQueue(remote, unreadableLocal: true).sync()

        XCTAssertEqual(localWrites, 0)
        XCTAssertTrue(remote.saves.isEmpty)
    }

    func testNotSignedInChangesNothing() async {
        local = document([workout("Mine", done: at(1))])
        let remote = FakeRemote()
        remote.fetchError = WorkoutHistoryRemoteError.notSignedIn

        await makeQueue(remote).sync()

        XCTAssertEqual(localWrites, 0)
        XCTAssertTrue(remote.saves.isEmpty)
    }

    func testOtherSaveErrorsStopWithoutRetrying() async {
        local = document([workout("Mine", done: at(1))])
        let remote = FakeRemote()
        remote.saveError = CocoaError(.fileWriteUnknown)

        await makeQueue(remote).sync()

        XCTAssertEqual(remote.fetchCount, 1)
    }

    func testClearAllReachesTheRemoteAndTheOtherDevice() async {
        let w = workout("Old", done: at(1))
        let remote = FakeRemote(document: document([w]))
        local = document([w]).cleared(at: at(50))

        await makeQueue(remote).sync()

        XCTAssertTrue(remote.document?.workouts.isEmpty ?? false)
        XCTAssertEqual(remote.document?.clearedAt, at(50))
        XCTAssertTrue(local.workouts.isEmpty)
    }

    func testDeletionReachesTheRemote() async {
        let w = workout("Doomed", done: at(1))
        let remote = FakeRemote(document: document([w]))
        local = document([w]).replacingWorkouts(with: [], now: at(20))

        await makeQueue(remote).sync()

        XCTAssertTrue(remote.document?.workouts.isEmpty ?? false)
        XCTAssertEqual(remote.document?.deletions[w.id], at(20))
    }
}
