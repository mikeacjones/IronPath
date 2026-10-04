import Foundation

/// User-created equipment. Each item is stored as its own synced record.
@Observable
@MainActor
final class CustomEquipmentStore {
    static let shared = CustomEquipmentStore(store: .shared)

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private var remoteChangeObserver: NSObjectProtocol?

    private(set) var customEquipment: [CustomEquipment] = []

    init(store: DocumentStore) {
        self.store = store
        reload()
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .documentStoreDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func reload() {
        customEquipment = store.values(.customEquipment, as: CustomEquipment.self)
            .sorted { $0.createdAt < $1.createdAt }
    }

    // MARK: - CRUD Operations

    /// - Throws: EquipmentError.duplicateEquipment if equipment with the same name exists
    func addEquipment(_ equipment: CustomEquipment) throws {
        guard !equipment.displayName.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw EquipmentError.invalidEquipmentName
        }
        if exists(name: equipment.displayName) {
            throw EquipmentError.duplicateEquipment(name: equipment.displayName)
        }
        customEquipment.append(equipment)
        store.upsert(equipment, kind: .customEquipment, id: equipment.id, sortDate: equipment.createdAt)
    }

    func updateEquipment(_ equipment: CustomEquipment) throws {
        guard let index = customEquipment.firstIndex(where: { $0.id == equipment.id }) else {
            throw EquipmentError.equipmentNotFound(id: equipment.id)
        }

        let normalizedName = equipment.displayName.lowercased().trimmingCharacters(in: .whitespaces)
        if customEquipment.contains(where: { $0.id != equipment.id && $0.displayName.lowercased() == normalizedName }) {
            throw EquipmentError.duplicateEquipment(name: equipment.displayName)
        }

        var updated = equipment
        updated.updatedAt = Date()
        customEquipment[index] = updated
        store.upsert(updated, kind: .customEquipment, id: updated.id, sortDate: updated.createdAt)
    }

    func deleteEquipment(id: UUID) {
        customEquipment.removeAll { $0.id == id }
        store.delete(.customEquipment, id: id)
    }

    func deleteAll() {
        customEquipment = []
        store.deleteAll(.customEquipment)
    }

    func getEquipment(id: UUID) -> CustomEquipment? {
        customEquipment.first { $0.id == id }
    }

    func getEquipment(ofType type: CustomEquipment.CustomEquipmentType) -> [CustomEquipment] {
        customEquipment.filter { $0.equipmentType == type }
    }

    // MARK: - Duplicate Checking

    func exists(name: String) -> Bool {
        let normalizedName = name.lowercased().trimmingCharacters(in: .whitespaces)
        return customEquipment.contains {
            $0.name.lowercased() == normalizedName ||
            $0.displayName.lowercased() == normalizedName
        }
    }
}
