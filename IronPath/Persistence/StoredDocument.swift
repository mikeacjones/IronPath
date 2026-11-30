import Foundation
import SwiftData

/// Categories of documents kept in the shared store.
enum DocumentKind: String, CaseIterable, Sendable {
    case workout
    case gymProfile
    case userProfile
    case customExercise
    case customEquipment
    case exercisePreference
    case trainingPlan
}

/// One persisted domain value (a workout, a gym profile, ...) encoded as JSON.
///
/// Each value is its own record so CloudKit syncs and merges them independently: two
/// devices logging different workouts can no longer overwrite each other. All attributes
/// have defaults and nothing is unique, as required for CloudKit-backed SwiftData.
@Model
final class StoredDocument {
    var documentID: UUID = UUID()
    var kind: String = ""
    @Attribute(.externalStorage) var payload: Data = Data()
    /// Domain date used for ordering (e.g. a workout's completion date).
    var sortDate: Date = Date.distantPast
    var modifiedAt: Date = Date()
    var schemaVersion: Int = 1

    init(documentID: UUID, kind: DocumentKind, payload: Data, sortDate: Date, modifiedAt: Date = Date()) {
        self.documentID = documentID
        self.kind = kind.rawValue
        self.payload = payload
        self.sortDate = sortDate
        self.modifiedAt = modifiedAt
    }
}
