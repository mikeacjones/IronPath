#if DEBUG
import CoreData
import Foundation
import OSLog
import SwiftData

/// Creates every record type and field of the SwiftData model in the CloudKit development
/// environment, so the schema can be deployed to production before release.
///
/// Launch a Debug build with `-initializeCloudKitSchema` on a device or simulator signed in
/// to iCloud. It uses a throwaway store, so local data is untouched.
enum CloudKitSchemaInitializer {
    static let launchArgument = "-initializeCloudKitSchema"
    static let containerIdentifier = "iCloud.com.kotrs.IronPath"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument) && !AppEnvironment.usesEphemeralStorage
    }

    static func run(types: [any PersistentModel.Type]) {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: types) else {
            AppLogger.persistence.error("CloudKit schema: could not build a managed object model")
            return
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "CloudKitSchema.store")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: containerIdentifier)
        description.shouldAddStoreAsynchronously = false

        let container = NSPersistentCloudKitContainer(name: "CloudKitSchema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError {
            AppLogger.persistence.error("CloudKit schema: store failed to load: \(loadError.localizedDescription)")
            return
        }

        do {
            try container.initializeCloudKitSchema()
            AppLogger.persistence.notice("CloudKit schema: development environment initialized")
        } catch {
            AppLogger.persistence.error("CloudKit schema: initialization failed: \(String(describing: error))")
        }

        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try? coordinator.remove(store)
        }
        try? coordinator.destroyPersistentStore(at: url, type: .sqlite)
    }
}
#endif
