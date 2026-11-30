import Foundation

// MARK: - Available Plate with Quantity

/// Represents a plate with its weight and available quantity (per side)
struct AvailablePlate: Codable, Hashable, Identifiable {
    var id: Double { weight }
    var weight: Double
    var count: Int  // Number available per side (nil/0 means unlimited)

    init(weight: Double, count: Int = 0) {
        self.weight = weight
        self.count = count
    }

    /// Check if this plate has a quantity limit
    var hasLimit: Bool {
        count > 0
    }
}

// Standard plate sizes - defined here to avoid circular dependencies during initialization
private let kStandardPlates: [Double] = [45, 35, 25, 10, 5, 2.5]
private let kStandardAvailablePlates: [AvailablePlate] = kStandardPlates.map { AvailablePlate(weight: $0, count: 0) }

// Standard kg plate sizes
private let kStandardKgPlates: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]
private let kStandardKgAvailablePlates: [AvailablePlate] = kStandardKgPlates.map { AvailablePlate(weight: $0, count: 0) }

// Standard kettlebell sets
private let kStandardKettlebells: [Double] = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 70, 80, 90, 100]
private let kStandardKgKettlebells: [Double] = [4, 8, 12, 16, 20, 24, 28, 32, 36, 40, 44, 48]

// MARK: - Gym Profile

/// Represents a gym location with specific equipment and settings
struct GymProfile: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var icon: String = "dumbbell.fill"
    var availableEquipment: Set<Equipment>

    // Weight unit preference (lbs vs kg)
    var preferredWeightUnit: WeightUnit = .pounds

    // Specific machines (Other Machines submenu)
    var availableMachines: Set<SpecificMachine> = []

    // Cable machine settings
    var defaultCableConfig: CableMachineConfig
    var cableMachineConfigs: [String: CableMachineConfig] = [:]

    // Dumbbell settings
    var dumbbellIncrement: Double = 5.0
    var dumbbellMinWeight: Double = 5.0
    var dumbbellMaxWeight: Double = 120.0
    var availableDumbbells: Set<Double>? = nil  // nil = use range mode, Set = use specific dumbbells

    /// The kettlebell weights the gym has, in `preferredWeightUnit`. Nil or empty means none
    /// are configured, and Equipment Load uses `standardKettlebells(for:)` instead.
    var availableKettlebells: [Double]? = nil

    // Plate settings
    var defaultAvailablePlates: [AvailablePlate] = kStandardAvailablePlates
    var exercisePlateConfigs: [String: [AvailablePlate]] = [:]
    var selectedBarWeight: Double = 45.0
    var customBarWeight: Double = 0.0  // Used when selectedBarWeight is set to custom (-1)

    // Per-exercise machine/sled weight (for leg press, smith machine, etc.)
    var exerciseMachineWeights: [String: Double] = [:]
    // Per-exercise single-sided flag (for T-bar row, landmine exercises, etc.)
    var exerciseSingleSided: [String: Bool] = [:]

    /// Version of the `SpecificMachine` list this profile's machine selection was made against.
    var machineCatalogVersion: Int = GymProfile.currentMachineCatalogVersion
    static let currentMachineCatalogVersion = 2

    // Explicit memberwise initializer (required since we have custom Decodable init)
    init(
        id: UUID = UUID(),
        name: String,
        icon: String = "dumbbell.fill",
        availableEquipment: Set<Equipment>,
        preferredWeightUnit: WeightUnit = .pounds,
        availableMachines: Set<SpecificMachine> = [],
        defaultCableConfig: CableMachineConfig,
        cableMachineConfigs: [String: CableMachineConfig] = [:],
        dumbbellIncrement: Double = 5.0,
        dumbbellMinWeight: Double = 5.0,
        dumbbellMaxWeight: Double = 120.0,
        availableDumbbells: Set<Double>? = nil,
        availableKettlebells: [Double]? = nil,
        defaultAvailablePlates: [AvailablePlate] = kStandardAvailablePlates,
        exercisePlateConfigs: [String: [AvailablePlate]] = [:],
        selectedBarWeight: Double = 45.0,
        customBarWeight: Double = 0.0,
        exerciseMachineWeights: [String: Double] = [:],
        exerciseSingleSided: [String: Bool] = [:]
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.availableEquipment = availableEquipment
        self.preferredWeightUnit = preferredWeightUnit
        self.availableMachines = availableMachines
        self.defaultCableConfig = defaultCableConfig
        self.cableMachineConfigs = cableMachineConfigs
        self.dumbbellIncrement = dumbbellIncrement
        self.dumbbellMinWeight = dumbbellMinWeight
        self.dumbbellMaxWeight = dumbbellMaxWeight
        self.availableDumbbells = availableDumbbells
        self.availableKettlebells = availableKettlebells
        self.defaultAvailablePlates = defaultAvailablePlates
        self.exercisePlateConfigs = exercisePlateConfigs
        self.selectedBarWeight = selectedBarWeight
        self.customBarWeight = customBarWeight
        self.exerciseMachineWeights = exerciseMachineWeights
        self.exerciseSingleSided = exerciseSingleSided
    }

    static var defaultProfile: GymProfile {
        GymProfile(
            name: "My Gym",
            icon: "dumbbell.fill",
            availableEquipment: Set(Equipment.allCases),
            availableMachines: Set(SpecificMachine.allCases),
            defaultCableConfig: .defaultConfig
        )
    }

    static var hotelProfile: GymProfile {
        GymProfile(
            name: "Hotel Gym",
            icon: "building.2.fill",
            availableEquipment: [.dumbbells, .bodyweightOnly, .resistanceBands],
            availableMachines: [],
            defaultCableConfig: .defaultConfig,
            dumbbellMaxWeight: 50.0
        )
    }

    static func defaultBarWeight(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 20.0 : 45.0
    }

    /// The standard kettlebell set for a unit, used when a profile has none configured.
    static func standardKettlebells(for unit: WeightUnit) -> [Double] {
        unit == .kilograms ? kStandardKgKettlebells : kStandardKettlebells
    }

    /// The heaviest kettlebell a profile can be given.
    static func kettlebellMaxWeight(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 200 : 440
    }

    /// Bar and sled weights offered as one-tap choices, in `unit`.
    static func barWeightPresets(for unit: WeightUnit) -> [Double] {
        unit == .kilograms ? [0, 10, 15, 20] : [0, 20, 35, 45]
    }

    static func defaultDumbbellIncrement(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 2.5 : 5.0
    }

    static func defaultDumbbellMinWeight(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 2.5 : 5.0
    }

    static func defaultDumbbellMaxWeight(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 50.0 : 120.0
    }

    mutating func convertEquipmentWeights(from sourceUnit: WeightUnit, to targetUnit: WeightUnit) {
        guard sourceUnit != targetUnit else { return }

        defaultCableConfig = defaultCableConfig.converted(from: sourceUnit, to: targetUnit)
        cableMachineConfigs = cableMachineConfigs.mapValues {
            $0.converted(from: sourceUnit, to: targetUnit)
        }

        // Min and max sit on the increment grid so the min...max stride lines up.
        let increment = Self.defaultDumbbellIncrement(for: targetUnit)
        dumbbellIncrement = increment
        dumbbellMinWeight = max(increment, (WeightUnit.convert(dumbbellMinWeight, from: sourceUnit, to: targetUnit) / increment).rounded() * increment)
        dumbbellMaxWeight = max(dumbbellMinWeight, (WeightUnit.convert(dumbbellMaxWeight, from: sourceUnit, to: targetUnit) / increment).rounded() * increment)
        availableDumbbells = availableDumbbells.map { dumbbells in
            let standard = GymSettings.standardDumbbells(for: targetUnit)
            return Set(dumbbells.map { Self.snap(WeightUnit.convert($0, from: sourceUnit, to: targetUnit), to: standard) })
        }

        availableKettlebells = availableKettlebells.map { weights in
            // A list still equal to the source unit's standard set becomes the target unit's
            // standard set, since 8 kg does not convert to a 17.5 lb kettlebell anyone sells.
            if Set(weights) == Set(Self.standardKettlebells(for: sourceUnit)) {
                return Self.standardKettlebells(for: targetUnit)
            }
            return Array(Set(weights.map { Self.convertEquipmentWeight($0, from: sourceUnit, to: targetUnit) })).sorted()
        }

        defaultAvailablePlates = Self.convertPlates(defaultAvailablePlates, from: sourceUnit, to: targetUnit)
        exercisePlateConfigs = exercisePlateConfigs.mapValues {
            Self.convertPlates($0, from: sourceUnit, to: targetUnit)
        }

        if selectedBarWeight != GymSettings.customBarWeightTag {
            selectedBarWeight = Self.convertEquipmentWeight(selectedBarWeight, from: sourceUnit, to: targetUnit)
        }
        if customBarWeight > 0 {
            customBarWeight = Self.convertEquipmentWeight(customBarWeight, from: sourceUnit, to: targetUnit)
        }
        exerciseMachineWeights = exerciseMachineWeights.mapValues {
            Self.convertEquipmentWeight($0, from: sourceUnit, to: targetUnit)
        }

        preferredWeightUnit = targetUnit
    }

    static func convertEquipmentWeight(_ weight: Double, from sourceUnit: WeightUnit, to targetUnit: WeightUnit) -> Double {
        guard sourceUnit != targetUnit else { return weight }
        let converted = WeightUnit.convert(weight, from: sourceUnit, to: targetUnit)
        let increment = targetUnit == .kilograms ? 1.25 : 2.5
        return (converted / increment).rounded() * increment
    }

    /// Nearest value from a list of real-world sizes (e.g. standard dumbbells).
    static func snap(_ weight: Double, to options: [Double]) -> Double {
        options.min { abs($0 - weight) < abs($1 - weight) } ?? weight
    }

    /// Maps plates onto the target unit's standard plate sizes, merging plates that land on the same size.
    static func convertPlates(_ plates: [AvailablePlate], from sourceUnit: WeightUnit, to targetUnit: WeightUnit) -> [AvailablePlate] {
        let standard = GymSettings.standardPlatesForUnit(targetUnit).map(\.weight)
        var merged: [Double: Int] = [:]
        var order: [Double] = []
        for plate in plates {
            let size = snap(WeightUnit.convert(plate.weight, from: sourceUnit, to: targetUnit), to: standard)
            if merged[size] == nil {
                order.append(size)
                merged[size] = plate.count
            } else if plate.count == 0 || merged[size] == 0 {
                merged[size] = 0
            } else {
                merged[size, default: 0] += plate.count
            }
        }
        return order.sorted(by: >).map { AvailablePlate(weight: $0, count: merged[$0] ?? 0) }
    }

    // Custom decoder to handle migration from older saved data without new properties
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "My Gym"
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? "dumbbell.fill"
        availableEquipment = try container.decodeLenientSet(Equipment.self, forKey: .availableEquipment) ?? Set(Equipment.allCases)
        let unit = try container.decodeIfPresent(WeightUnit.self, forKey: .preferredWeightUnit) ?? .pounds
        preferredWeightUnit = unit
        availableMachines = try container.decodeLenientSet(SpecificMachine.self, forKey: .availableMachines) ?? []
        let catalogVersion = try container.decodeIfPresent(Int.self, forKey: .machineCatalogVersion) ?? 1
        if catalogVersion < 2 && availableEquipment.contains(.cables) {
            availableMachines.formUnion(SpecificMachine.addedInCatalogV2)
        }
        machineCatalogVersion = Self.currentMachineCatalogVersion
        defaultCableConfig = (try? container.decodeIfPresent(CableMachineConfig.self, forKey: .defaultCableConfig)) ?? .defaultConfig
        cableMachineConfigs = (try? container.decodeIfPresent([String: CableMachineConfig].self, forKey: .cableMachineConfigs)) ?? [:]
        dumbbellIncrement = try container.decodeIfPresent(Double.self, forKey: .dumbbellIncrement) ?? Self.defaultDumbbellIncrement(for: unit)
        dumbbellMinWeight = try container.decodeIfPresent(Double.self, forKey: .dumbbellMinWeight) ?? Self.defaultDumbbellMinWeight(for: unit)
        dumbbellMaxWeight = try container.decodeIfPresent(Double.self, forKey: .dumbbellMaxWeight) ?? Self.defaultDumbbellMaxWeight(for: unit)
        availableDumbbells = try container.decodeIfPresent(Set<Double>.self, forKey: .availableDumbbells)
        availableKettlebells = try? container.decodeIfPresent([Double].self, forKey: .availableKettlebells)

        // Migration: Try new format first, fall back to old format [Double]
        do {
            if let newPlates = try container.decodeIfPresent([AvailablePlate].self, forKey: .defaultAvailablePlates) {
                defaultAvailablePlates = newPlates
            } else {
                defaultAvailablePlates = kStandardAvailablePlates
            }
        } catch {
            // Failed to decode as new format, try old format
            if let oldPlates = try? container.decodeIfPresent([Double].self, forKey: .defaultAvailablePlates) {
                defaultAvailablePlates = oldPlates.map { AvailablePlate(weight: $0, count: 0) }
            } else {
                defaultAvailablePlates = kStandardAvailablePlates
            }
        }

        // Migration: Try new format first, fall back to old format [String: [Double]]
        do {
            if let newConfigs = try container.decodeIfPresent([String: [AvailablePlate]].self, forKey: .exercisePlateConfigs) {
                exercisePlateConfigs = newConfigs
            } else {
                exercisePlateConfigs = [:]
            }
        } catch {
            // Failed to decode as new format, try old format
            if let oldConfigs = try? container.decodeIfPresent([String: [Double]].self, forKey: .exercisePlateConfigs) {
                exercisePlateConfigs = oldConfigs.mapValues { plates in
                    plates.map { AvailablePlate(weight: $0, count: 0) }
                }
            } else {
                exercisePlateConfigs = [:]
            }
        }

        selectedBarWeight = try container.decodeIfPresent(Double.self, forKey: .selectedBarWeight) ?? 45.0
        customBarWeight = try container.decodeIfPresent(Double.self, forKey: .customBarWeight) ?? 0.0
        exerciseMachineWeights = try container.decodeIfPresent([String: Double].self, forKey: .exerciseMachineWeights) ?? [:]
        exerciseSingleSided = try container.decodeIfPresent([String: Bool].self, forKey: .exerciseSingleSided) ?? [:]
    }
}


// MARK: - Gym Profile Manager

/// Manages gym profiles. Each profile is stored as its own synced record; the active
/// profile choice is per-device.
@Observable
@MainActor
final class GymProfileManager {
    static let shared = GymProfileManager(store: .shared, defaults: AppEnvironment.defaults)

    private static let activeProfileKey = "activeGymProfileId"
    private static let autoCreatedProfileKey = "autoCreatedGymProfileId"

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pendingSaveIDs: Set<UUID> = []
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var remoteChangeObserver: NSObjectProtocol?

    private(set) var profiles: [GymProfile] = []

    private(set) var activeProfileId: UUID? {
        didSet { defaults.set(activeProfileId?.uuidString, forKey: Self.activeProfileKey) }
    }

    var activeProfile: GymProfile? {
        guard let id = activeProfileId else { return profiles.first }
        return profiles.first { $0.id == id } ?? profiles.first
    }

    init(store: DocumentStore, defaults: UserDefaults) {
        self.store = store
        self.defaults = defaults
        reload()
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .documentStoreDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.flushPendingSaves()
                self.reload()
            }
        }
    }

    func reload() {
        var loaded = store.values(.gymProfile, as: GymProfile.self)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        // A placeholder profile created before synced profiles arrived is dropped once real ones show up.
        if let autoID = defaults.string(forKey: Self.autoCreatedProfileKey).flatMap(UUID.init(uuidString:)),
           loaded.count > 1,
           loaded.contains(where: { $0.id == autoID }) {
            store.delete(.gymProfile, id: autoID)
            loaded.removeAll { $0.id == autoID }
            defaults.removeObject(forKey: Self.autoCreatedProfileKey)
        }

        if loaded.isEmpty && store.count(.gymProfile) == 0 {
            let profile = GymProfile.defaultProfile
            store.upsert(profile, kind: .gymProfile, id: profile.id, sortDate: Date())
            defaults.set(profile.id.uuidString, forKey: Self.autoCreatedProfileKey)
            loaded = [profile]
        } else if loaded.isEmpty {
            // Records exist but none decode (newer app version wrote them). Work from an
            // unsaved default rather than overwriting data we can't read.
            loaded = [GymProfile.defaultProfile]
        }

        profiles = loaded

        let storedID = defaults.string(forKey: Self.activeProfileKey).flatMap(UUID.init(uuidString:))
        if let storedID, loaded.contains(where: { $0.id == storedID }) {
            activeProfileId = storedID
        } else {
            activeProfileId = loaded.first?.id
        }
    }

    func addProfile(_ profile: GymProfile) {
        profiles.append(profile)
        persist(profile.id, immediately: true)
    }

    func updateProfile(_ profile: GymProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        persist(profile.id, immediately: true)
    }

    /// Mutates the active profile in place. Saves are coalesced so slider/stepper edits
    /// don't write a record per tick.
    func updateActiveProfile(_ mutate: (inout GymProfile) -> Void) {
        guard let id = activeProfile?.id,
              let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        var profile = profiles[index]
        mutate(&profile)
        profiles[index] = profile
        persist(id, immediately: false)
    }

    func deleteProfile(_ profile: GymProfile) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == profile.id }
        pendingSaveIDs.remove(profile.id)
        store.delete(.gymProfile, id: profile.id)
        if profile.id == activeProfileId {
            activeProfileId = profiles.first?.id
        }
    }

    func switchToProfile(_ profile: GymProfile) {
        guard profiles.contains(where: { $0.id == profile.id }) else { return }
        flushPendingSaves()
        activeProfileId = profile.id
    }

    /// Writes any coalesced profile edits to the store.
    func flushPendingSaves() {
        saveTask?.cancel()
        saveTask = nil
        let ids = pendingSaveIDs
        pendingSaveIDs = []
        for id in ids {
            guard let profile = profiles.first(where: { $0.id == id }) else { continue }
            store.upsert(profile, kind: .gymProfile, id: id, sortDate: Date())
        }
    }

    private func persist(_ id: UUID, immediately: Bool) {
        if defaults.string(forKey: Self.autoCreatedProfileKey) == id.uuidString {
            defaults.removeObject(forKey: Self.autoCreatedProfileKey)
        }
        pendingSaveIDs.insert(id)
        if immediately {
            flushPendingSaves()
            return
        }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flushPendingSaves()
        }
    }
}

// MARK: - Gym Settings

/// Equipment settings for the active gym profile. Reads and writes go straight to the
/// active profile, so there is a single source of truth.
@Observable
@MainActor
final class GymSettings {
    static let shared = GymSettings(profileManager: .shared)

    @ObservationIgnored private let profileManager: GymProfileManager

    init(profileManager: GymProfileManager) {
        self.profileManager = profileManager
    }

    private var profile: GymProfile {
        profileManager.activeProfile ?? .defaultProfile
    }

    private func update(_ mutate: (inout GymProfile) -> Void) {
        profileManager.updateActiveProfile(mutate)
    }

    var cableMachineConfigs: [String: CableMachineConfig] {
        get { profile.cableMachineConfigs }
        set { update { $0.cableMachineConfigs = newValue } }
    }

    var defaultCableConfig: CableMachineConfig {
        get { profile.defaultCableConfig }
        set { update { $0.defaultCableConfig = newValue } }
    }

    var dumbbellIncrement: Double {
        get { profile.dumbbellIncrement }
        set { update { $0.dumbbellIncrement = newValue } }
    }

    var dumbbellMinWeight: Double {
        get { profile.dumbbellMinWeight }
        set { update { $0.dumbbellMinWeight = newValue } }
    }

    var dumbbellMaxWeight: Double {
        get { profile.dumbbellMaxWeight }
        set { update { $0.dumbbellMaxWeight = newValue } }
    }

    /// Specific dumbbells owned; nil means use the min/max/increment range.
    var availableDumbbells: Set<Double>? {
        get { profile.availableDumbbells }
        set { update { $0.availableDumbbells = newValue } }
    }

    var availableKettlebells: [Double]? {
        get { profile.availableKettlebells }
        set { update { $0.availableKettlebells = newValue } }
    }

    var exercisePlateConfigs: [String: [AvailablePlate]] {
        get { profile.exercisePlateConfigs }
        set { update { $0.exercisePlateConfigs = newValue } }
    }

    var defaultAvailablePlates: [AvailablePlate] {
        get { profile.defaultAvailablePlates }
        set { update { $0.defaultAvailablePlates = newValue } }
    }

    var selectedBarWeight: Double {
        get { profile.selectedBarWeight }
        set { update { $0.selectedBarWeight = newValue } }
    }

    var customBarWeight: Double {
        get { profile.customBarWeight }
        set { update { $0.customBarWeight = newValue } }
    }

    var exerciseMachineWeights: [String: Double] {
        get { profile.exerciseMachineWeights }
        set { update { $0.exerciseMachineWeights = newValue } }
    }

    var exerciseSingleSided: [String: Bool] {
        get { profile.exerciseSingleSided }
        set { update { $0.exerciseSingleSided = newValue } }
    }

    var preferredWeightUnit: WeightUnit {
        profile.preferredWeightUnit
    }

    var effectiveBarWeight: Double {
        selectedBarWeight == Self.customBarWeightTag ? customBarWeight : selectedBarWeight
    }

    /// Constant to indicate custom bar weight is selected
    static let customBarWeightTag: Double = -1.0

    static let standardPlates: [AvailablePlate] = kStandardAvailablePlates
    static let standardPlatesKg: [AvailablePlate] = kStandardKgAvailablePlates

    static func standardPlatesForUnit(_ unit: WeightUnit) -> [AvailablePlate] {
        unit == .kilograms ? standardPlatesKg : standardPlates
    }

    /// Standard dumbbell sizes commonly found in gyms (in lbs)
    static let standardDumbbells: [Double] = [
        2.5, 5, 7.5, 10, 12.5, 15, 17.5, 20, 22.5, 25,
        27.5, 30, 32.5, 35, 37.5, 40, 42.5, 45, 47.5, 50,
        52.5, 55, 57.5, 60, 65, 70, 75, 80, 85, 90,
        95, 100, 105, 110, 115, 120, 125, 130, 135, 140,
        145, 150
    ]

    /// Standard dumbbell sizes commonly found in kg gyms
    static let standardDumbbellsKg: [Double] = [
        1, 2, 2.5, 3, 4, 5, 6, 7, 7.5, 8, 9, 10,
        12, 12.5, 14, 15, 16, 17.5, 18, 20, 22, 22.5, 24, 25, 26, 27.5, 28, 30,
        32, 32.5, 34, 35, 36, 37.5, 38, 40, 42, 42.5, 44, 45, 46, 47.5, 48, 50,
        52, 52.5, 54, 55, 56, 57.5, 58, 60, 65, 70
    ]

    static func standardDumbbells(for unit: WeightUnit) -> [Double] {
        unit == .kilograms ? standardDumbbellsKg : standardDumbbells
    }

    /// Common dumbbell sizes for hotel/limited gyms (in lbs)
    static let limitedDumbbells: [Double] = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50]

    /// Common dumbbell sizes for hotel/limited kg gyms
    static let limitedDumbbellsKg: [Double] = [2, 4, 6, 8, 10, 12, 14, 16, 18, 20]

    // MARK: Plates

    func availablePlates(for exerciseName: String) -> [AvailablePlate] {
        exercisePlateConfigs[exerciseName] ?? defaultAvailablePlates
    }

    func setAvailablePlates(_ plates: [AvailablePlate], for exerciseName: String) {
        exercisePlateConfigs[exerciseName] = plates
    }

    func hasCustomPlateConfig(for exerciseName: String) -> Bool {
        exercisePlateConfigs[exerciseName] != nil
    }

    func resetPlateConfig(for exerciseName: String) {
        exercisePlateConfigs.removeValue(forKey: exerciseName)
    }

    // MARK: Machine / bar weight

    func machineWeight(for exerciseName: String, equipment: Equipment) -> Double {
        if let weight = exerciseMachineWeights[exerciseName] {
            return weight
        }
        switch equipment {
        case .barbell, .squat, .trapBar:
            return effectiveBarWeight
        case .smithMachine:
            return preferredWeightUnit == .kilograms ? 10 : 20
        default:
            return 0
        }
    }

    func setMachineWeight(_ weight: Double, for exerciseName: String) {
        exerciseMachineWeights[exerciseName] = weight
    }

    func hasCustomMachineWeight(for exerciseName: String) -> Bool {
        exerciseMachineWeights[exerciseName] != nil
    }

    func resetMachineWeight(for exerciseName: String) {
        exerciseMachineWeights.removeValue(forKey: exerciseName)
    }

    func isSingleSided(for exerciseName: String) -> Bool {
        exerciseSingleSided[exerciseName] ?? false
    }

    func setSingleSided(_ value: Bool, for exerciseName: String) {
        if value {
            exerciseSingleSided[exerciseName] = true
        } else {
            exerciseSingleSided.removeValue(forKey: exerciseName)
        }
    }

    // MARK: Cables

    func cableConfig(for exerciseName: String) -> CableMachineConfig {
        cableMachineConfigs[exerciseName] ?? defaultCableConfig
    }

    func setCableConfig(_ config: CableMachineConfig, for exerciseName: String) {
        cableMachineConfigs[exerciseName] = config
    }

    // MARK: Valid weights

    /// The active profile's equipment in the profile's own unit, which is the unit
    /// plans and suggestions are built in.
    private func station(for equipment: Equipment, exerciseName: String?) -> EquipmentLoad.Station {
        EquipmentLoad(profile: profile, unit: profile.preferredWeightUnit)
            .on(equipment, exercise: exerciseName)
    }

    /// Loads achievable with the configured equipment. Empty means any value is allowed.
    func validWeights(for equipment: Equipment, exerciseName: String? = nil) -> [Double] {
        let station = station(for: equipment, exerciseName: exerciseName)
        guard station.isConstrained else { return [] }
        let ceiling = preferredWeightUnit == .kilograms ? 300.0 : 700.0
        return station.weights(upTo: ceiling)
    }

    func roundToValidWeight(_ weight: Double, for equipment: Equipment, exerciseName: String? = nil) -> Double {
        station(for: equipment, exerciseName: exerciseName).nearest(to: weight)
    }

    func nextWeightUp(from weight: Double, for equipment: Equipment, exerciseName: String? = nil) -> Double {
        station(for: equipment, exerciseName: exerciseName).next(above: weight) ?? weight
    }

    /// Largest valid weight at or below the target; the lightest valid weight when the
    /// target is below everything loadable.
    func weightAtOrBelow(_ weight: Double, for equipment: Equipment, exerciseName: String? = nil) -> Double {
        let station = station(for: equipment, exerciseName: exerciseName)
        guard station.isConstrained else { return weight }
        let nearest = station.nearest(to: weight)
        if nearest <= weight + 0.001 { return nearest }
        return station.next(below: weight) ?? station.nearest(to: 0)
    }
}
