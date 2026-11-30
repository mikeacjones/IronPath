import CoreData
import Foundation
import OSLog
import SwiftData

extension Notification.Name {
    /// Posted on the main actor after CloudKit imports changes from another device.
    static let documentStoreDidChange = Notification.Name("documentStoreDidChange")
}

/// Typed access to `StoredDocument` records.
///
/// Records that fail to decode are skipped and left untouched, so a value written by a
/// newer build (or a corrupt record) never causes other data to be dropped or overwritten.
@MainActor
final class DocumentStore {
    static let shared = DocumentStore(container: PersistenceController.makeContainer())

    let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var remoteChangeObserver: NSObjectProtocol?
    private var remoteChangeTask: Task<Void, Never>?

    /// Number of records skipped during the most recent fetches because they couldn't be decoded.
    private(set) var undecodableDocumentCount = 0

    init(container: ModelContainer) {
        self.container = container
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleRemoteChangeNotification()
            }
        }
    }

    // MARK: - Reading

    func values<T: Decodable>(_ kind: DocumentKind, as type: T.Type = T.self) -> [T] {
        var failures = 0
        let decoded: [T] = records(of: kind).compactMap { record in
            do {
                return try decoder.decode(T.self, from: record.payload)
            } catch {
                failures += 1
                AppLogger.persistence.error("Skipping undecodable \(kind.rawValue) \(record.documentID): \(error.localizedDescription)")
                return nil
            }
        }
        undecodableDocumentCount = failures
        return decoded
    }

    func value<T: Decodable>(_ kind: DocumentKind, id: UUID, as type: T.Type = T.self) -> T? {
        guard let record = records(of: kind, id: id).first else { return nil }
        return try? decoder.decode(T.self, from: record.payload)
    }

    func contains(_ kind: DocumentKind, id: UUID) -> Bool {
        !records(of: kind, id: id).isEmpty
    }

    func count(_ kind: DocumentKind) -> Int {
        records(of: kind).count
    }

    // MARK: - Writing

    func upsert<T: Encodable>(_ value: T, kind: DocumentKind, id: UUID, sortDate: Date = Date.distantPast) {
        let payload: Data
        do {
            payload = try encoder.encode(value)
        } catch {
            AppLogger.persistence.error("Failed to encode \(kind.rawValue) \(id): \(error.localizedDescription)")
            return
        }

        if let existing = records(of: kind, id: id).first {
            existing.payload = payload
            existing.sortDate = sortDate
            existing.modifiedAt = Date()
        } else {
            context.insert(StoredDocument(documentID: id, kind: kind, payload: payload, sortDate: sortDate))
        }
        save()
    }

    /// Inserts many values in a single save. Existing IDs are left unchanged.
    ///
    /// `modifiedAt` is the age the new records claim. When sync later delivers another
    /// record with the same ID, the newer `modifiedAt` wins, so an import of old data
    /// passes `.distantPast` to lose to anything written since.
    @discardableResult
    func insertMissing<T: Encodable>(
        _ values: [(value: T, id: UUID, sortDate: Date)],
        kind: DocumentKind,
        modifiedAt: Date = Date()
    ) -> Int {
        let existingIDs = Set(records(of: kind).map(\.documentID))
        var inserted = 0
        for item in values where !existingIDs.contains(item.id) {
            guard let payload = try? encoder.encode(item.value) else { continue }
            context.insert(StoredDocument(
                documentID: item.id,
                kind: kind,
                payload: payload,
                sortDate: item.sortDate,
                modifiedAt: modifiedAt
            ))
            inserted += 1
        }
        if inserted > 0 { save() }
        return inserted
    }

    func delete(_ kind: DocumentKind, id: UUID) {
        for record in records(of: kind, id: id) {
            context.delete(record)
        }
        save()
    }

    func deleteAll(_ kind: DocumentKind) {
        for record in rawRecords(of: kind) {
            context.delete(record)
        }
        save()
    }

    // MARK: - Internals

    /// Records of a kind with sync duplicates removed (newest modification wins).
    private func records(of kind: DocumentKind) -> [StoredDocument] {
        let all = rawRecords(of: kind)
        var newestByID: [UUID: StoredDocument] = [:]
        var duplicates: [StoredDocument] = []
        for record in all {
            if let current = newestByID[record.documentID] {
                if record.modifiedAt > current.modifiedAt {
                    duplicates.append(current)
                    newestByID[record.documentID] = record
                } else {
                    duplicates.append(record)
                }
            } else {
                newestByID[record.documentID] = record
            }
        }
        if !duplicates.isEmpty {
            duplicates.forEach(context.delete)
            save()
        }
        return all.filter { newestByID[$0.documentID] === $0 }
    }

    private func records(of kind: DocumentKind, id: UUID) -> [StoredDocument] {
        let raw = kind.rawValue
        let descriptor = FetchDescriptor<StoredDocument>(
            predicate: #Predicate { $0.kind == raw && $0.documentID == id },
            sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    private func rawRecords(of kind: DocumentKind) -> [StoredDocument] {
        let raw = kind.rawValue
        let descriptor = FetchDescriptor<StoredDocument>(
            predicate: #Predicate { $0.kind == raw },
            sortBy: [SortDescriptor(\.sortDate)]
        )
        do {
            return try context.fetch(descriptor)
        } catch {
            AppLogger.persistence.error("Fetch failed for \(raw): \(error.localizedDescription)")
            return []
        }
    }

    private func save() {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            AppLogger.persistence.error("Save failed: \(error.localizedDescription)")
        }
    }

    private func scheduleRemoteChangeNotification() {
        remoteChangeTask?.cancel()
        remoteChangeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            NotificationCenter.default.post(name: .documentStoreDidChange, object: nil)
        }
    }
}
