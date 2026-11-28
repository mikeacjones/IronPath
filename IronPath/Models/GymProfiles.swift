import Foundation

// MARK: - Gym Profiles

/// The lifter's Gym Profiles and which one is active.
///
/// Built once at the composition root; views read it with `@Environment(GymProfiles.self)`.
/// Edit the active profile through `active`, which works with `@Bindable`:
/// `Stepper("Increment", value: $gymProfiles.active.dumbbellIncrement, in: 1...10)`.
///
/// Every edit that changes something saves once. Loading never saves, so launching with
/// nothing changed leaves what is stored (and the iCloud copy) alone, and undecodable stored
/// data stays untouched until the first edit. Nothing throws.
@Observable
@MainActor
final class GymProfiles {
    private let storage: any GymProfileStorage

    /// Never empty.
    private(set) var all: [GymProfile]

    /// Always the id of a member of `all`.
    private(set) var activeID: UUID

    /// The active profile. Setting replaces the profile with the same id and saves.
    /// Assigning a profile with a different id is a programmer error: it asserts in debug
    /// builds and is ignored in release builds.
    var active: GymProfile {
        get { all[activeIndex] }
        set {
            guard newValue.id == activeID else {
                assertionFailure("GymProfiles.active was assigned a profile with a different id")
                return
            }
            update(newValue)
        }
    }

    var canDelete: Bool { all.count > 1 }

    init(storage: any GymProfileStorage) {
        self.storage = storage
        let stored = storage.load()
        let decoded = Self.decode(stored.profiles) ?? [.defaultProfile]
        self.all = decoded
        self.activeID = Self.resolveActiveID(
            stored: stored.activeProfileID,
            current: nil,
            in: decoded
        )
        storage.onRemoteChange { [weak self] in
            self?.reloadAfterRemoteChange()
        }
    }

    // MARK: - Editing

    /// Adds a profile without switching to it. A profile whose id is already present is ignored.
    func add(_ profile: GymProfile) {
        guard !all.contains(where: { $0.id == profile.id }) else { return }
        all.append(profile)
        saveProfiles()
    }

    /// Replaces the profile with the same id as `profile`. An unknown id, or a profile equal
    /// to the one held, does nothing.
    func update(_ profile: GymProfile) {
        guard let index = all.firstIndex(where: { $0.id == profile.id }),
              all[index] != profile else { return }
        all[index] = profile
        saveProfiles()
    }

    /// Deletes a profile. Returns false and changes nothing for the last profile or an unknown id.
    /// Deleting the active profile makes the first remaining profile active.
    @discardableResult
    func delete(id: UUID) -> Bool {
        guard all.count > 1, let index = all.firstIndex(where: { $0.id == id }) else { return false }
        all.remove(at: index)
        saveProfiles()
        if id == activeID {
            activeID = all[0].id
            storage.saveActiveProfileID(activeID)
        }
        return true
    }

    /// Makes a profile active. An unknown id, or the id already active, does nothing.
    func switchTo(id: UUID) {
        guard id != activeID, all.contains(where: { $0.id == id }) else { return }
        activeID = id
        storage.saveActiveProfileID(id)
    }

    // MARK: - Derived

    /// The Equipment Load the root puts in the environment: the active profile in the
    /// unit of `workout` if there is one, else the profile's unit.
    func equipmentLoad(workout: Workout?) -> EquipmentLoad {
        EquipmentLoad(profile: active, workout: workout)
    }

    // MARK: - Private

    private var activeIndex: Int {
        all.firstIndex { $0.id == activeID } ?? 0
    }

    private func saveProfiles() {
        guard let data = try? JSONEncoder().encode(all) else { return }
        storage.saveProfiles(data)
    }

    /// Takes what storage now holds without writing it back. Undecodable or empty profile
    /// data leaves the profiles in memory as they are.
    private func reloadAfterRemoteChange() {
        let stored = storage.load()
        if stored.profiles != nil {
            guard let decoded = Self.decode(stored.profiles) else { return }
            all = decoded
        }
        activeID = Self.resolveActiveID(stored: stored.activeProfileID, current: activeID, in: all)
    }

    private static func decode(_ data: Data?) -> [GymProfile]? {
        guard let data,
              let profiles = try? JSONDecoder().decode([GymProfile].self, from: data),
              !profiles.isEmpty else { return nil }
        return profiles
    }

    /// The stored id if it names a profile, else the current id if it still does, else the first profile.
    private static func resolveActiveID(stored: UUID?, current: UUID?, in profiles: [GymProfile]) -> UUID {
        if let stored, profiles.contains(where: { $0.id == stored }) { return stored }
        if let current, profiles.contains(where: { $0.id == current }) { return current }
        return profiles[0].id
    }
}

// MARK: - Storage seam

/// What is stored for the Gym Profiles. The profiles are JSON-encoded `[GymProfile]`, so
/// the migration of old plate formats in `GymProfile.init(from:)` stays above the seam.
struct StoredGymProfiles: Equatable, Sendable {
    /// Nil if never saved.
    var profiles: Data?
    var activeProfileID: UUID?
}

@MainActor
protocol GymProfileStorage: AnyObject {
    func load() -> StoredGymProfiles
    func saveProfiles(_ data: Data)
    func saveActiveProfileID(_ id: UUID)
    /// One subscriber. Called when gym data arrives from iCloud; the subscriber then calls `load()`.
    func onRemoteChange(_ handler: @escaping @MainActor () -> Void)
}

/// Storage held in memory, for tests and previews.
@MainActor
final class InMemoryGymProfileStorage: GymProfileStorage {
    private(set) var stored: StoredGymProfiles
    /// Times `saveProfiles` was called.
    private(set) var profileSaveCount = 0
    /// Times `saveActiveProfileID` was called.
    private(set) var activeProfileIDSaveCount = 0
    private var handler: (@MainActor () -> Void)?

    init(profiles: Data? = nil, activeProfileID: UUID? = nil) {
        stored = StoredGymProfiles(profiles: profiles, activeProfileID: activeProfileID)
    }

    convenience init(profiles: [GymProfile], activeProfileID: UUID? = nil) {
        self.init(profiles: try? JSONEncoder().encode(profiles), activeProfileID: activeProfileID)
    }

    func load() -> StoredGymProfiles { stored }

    func saveProfiles(_ data: Data) {
        stored.profiles = data
        profileSaveCount += 1
    }

    func saveActiveProfileID(_ id: UUID) {
        stored.activeProfileID = id
        activeProfileIDSaveCount += 1
    }

    func onRemoteChange(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    /// Replaces what is stored as an iCloud change would, then tells the subscriber.
    func simulateRemoteChange(profiles: Data?, activeProfileID: UUID? = nil) {
        stored = StoredGymProfiles(profiles: profiles, activeProfileID: activeProfileID)
        handler?()
    }

    func simulateRemoteChange(profiles: [GymProfile], activeProfileID: UUID? = nil) {
        simulateRemoteChange(profiles: try? JSONEncoder().encode(profiles), activeProfileID: activeProfileID)
    }
}
