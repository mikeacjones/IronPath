import Foundation
import OSLog
import SwiftData

/// Builds the SwiftData container, syncing through the app's CloudKit container when the
/// entitlement and an iCloud account are available.
enum PersistenceController {
    static func makeContainer() -> ModelContainer {
        let schema = Schema([StoredDocument.self])

        if AppEnvironment.usesEphemeralStorage {
            return makeInMemoryContainer(schema: schema)
        }

        #if DEBUG
        if CloudKitSchemaInitializer.isRequested {
            CloudKitSchemaInitializer.run(types: [StoredDocument.self])
        }
        #endif

        do {
            let config = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            AppLogger.persistence.error("CloudKit-backed store unavailable, using local store: \(error.localizedDescription)")
        }

        do {
            let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            AppLogger.persistence.fault("Local store failed to open, falling back to memory: \(error.localizedDescription)")
            return makeInMemoryContainer(schema: schema)
        }
    }

    static func makeInMemoryContainer(schema: Schema = Schema([StoredDocument.self])) -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("In-memory ModelContainer could not be created: \(error)")
        }
    }
}
