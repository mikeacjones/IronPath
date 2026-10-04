import XCTest
import SwiftData
@testable import IronPath

@MainActor
final class DocumentStoreTests: XCTestCase {
    private struct Item: Codable, Equatable {
        var name: String
    }

    func testUpsertInsertsThenUpdates() {
        let store = TestStores.makeStore()
        let id = UUID()

        store.upsert(Item(name: "a"), kind: .workout, id: id)
        store.upsert(Item(name: "b"), kind: .workout, id: id)

        XCTAssertEqual(store.count(.workout), 1)
        XCTAssertEqual(store.value(.workout, id: id, as: Item.self), Item(name: "b"))
    }

    func testKindsAreIsolated() {
        let store = TestStores.makeStore()
        store.upsert(Item(name: "w"), kind: .workout, id: UUID())
        store.upsert(Item(name: "g"), kind: .gymProfile, id: UUID())

        XCTAssertEqual(store.values(.workout, as: Item.self), [Item(name: "w")])
        store.deleteAll(.workout)
        XCTAssertEqual(store.count(.workout), 0)
        XCTAssertEqual(store.count(.gymProfile), 1)
    }

    func testValuesAreOrderedBySortDate() {
        let store = TestStores.makeStore()
        store.upsert(Item(name: "late"), kind: .workout, id: UUID(), sortDate: Date(timeIntervalSince1970: 200))
        store.upsert(Item(name: "early"), kind: .workout, id: UUID(), sortDate: Date(timeIntervalSince1970: 100))

        XCTAssertEqual(store.values(.workout, as: Item.self).map(\.name), ["early", "late"])
    }

    func testUndecodableRecordIsSkippedAndKept() throws {
        let store = TestStores.makeStore()
        store.upsert(Item(name: "good"), kind: .workout, id: UUID())
        let badID = UUID()
        store.container.mainContext.insert(StoredDocument(documentID: badID, kind: .workout, payload: Data("{\"nope\":1}".utf8), sortDate: .now))
        try store.container.mainContext.save()

        XCTAssertEqual(store.values(.workout, as: Item.self), [Item(name: "good")])
        XCTAssertEqual(store.undecodableDocumentCount, 1)
        XCTAssertTrue(store.contains(.workout, id: badID), "Unreadable records must not be deleted")
    }

    func testSyncDuplicatesResolveToNewest() throws {
        let store = TestStores.makeStore()
        let id = UUID()
        let context = store.container.mainContext
        let encoder = JSONEncoder()
        context.insert(StoredDocument(documentID: id, kind: .workout, payload: try encoder.encode(Item(name: "old")), sortDate: .now, modifiedAt: Date(timeIntervalSince1970: 1)))
        context.insert(StoredDocument(documentID: id, kind: .workout, payload: try encoder.encode(Item(name: "new")), sortDate: .now, modifiedAt: Date(timeIntervalSince1970: 2)))
        try context.save()

        XCTAssertEqual(store.values(.workout, as: Item.self), [Item(name: "new")])
        XCTAssertEqual(store.count(.workout), 1)
    }

    func testInsertMissingSkipsExistingIDs() {
        let store = TestStores.makeStore()
        let existing = UUID()
        store.upsert(Item(name: "keep"), kind: .workout, id: existing)

        let inserted = store.insertMissing([
            (Item(name: "overwrite?"), existing, Date()),
            (Item(name: "new"), UUID(), Date())
        ], kind: .workout)

        XCTAssertEqual(inserted, 1)
        XCTAssertEqual(store.value(.workout, id: existing, as: Item.self), Item(name: "keep"))
    }
}
