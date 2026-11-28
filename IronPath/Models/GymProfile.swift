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

private let kStandardDumbbells: [Double] = [
        2.5, 5, 7.5, 10, 12.5, 15, 17.5, 20, 22.5, 25,
        27.5, 30, 32.5, 35, 37.5, 40, 42.5, 45, 47.5, 50,
        52.5, 55, 57.5, 60, 65, 70, 75, 80, 85, 90,
        95, 100, 105, 110, 115, 120, 125, 130, 135, 140,
        145, 150
    ]

private let kLimitedDumbbells: [Double] = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50]

private let kLimitedKgDumbbells: [Double] = [2, 4, 6, 8, 10, 12, 14, 16, 18, 20]

private let kStandardKgDumbbells: [Double] = [
        1, 2, 3, 4, 5, 6, 7, 8, 9, 10,
        12, 14, 16, 18, 20, 22, 24, 26, 28, 30,
        32, 34, 36, 38, 40, 42, 44, 46, 48, 50,
        52, 54, 56, 58, 60, 65, 70
    ]

private let kStandardKettlebells: [Double] = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 70, 80, 90, 100]
private let kStandardKgKettlebells: [Double] = [4, 8, 12, 16, 20, 24, 28, 32, 36, 40, 44, 48]

// MARK: - Exercise Equipment

/// One exercise's overrides of a Gym Profile's equipment. nil / false means "use the gym default".
struct ExerciseEquipment: Equatable, Sendable {
    var plates: [AvailablePlate]?
    var cable: CableMachineConfig?
    var machineWeight: Double?
    var isSingleSided: Bool
}

// MARK: - Gym Profile

/// Represents a gym location with specific equipment and settings
struct GymProfile: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var icon: String = "dumbbell.fill"
    var availableEquipment: Set<Equipment>

    // Weight unit preference (lbs vs kg)
    /// Changing this alone relabels numbers without converting them. To change a profile's
    /// unit, call `EquipmentLoad.convertEquipment(in:to:)` on a copy, then `GymProfiles.update`.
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

    /// The standard plate set for a unit (unlimited counts).
    static func standardPlates(for unit: WeightUnit) -> [AvailablePlate] {
        unit == .kilograms ? kStandardKgAvailablePlates : kStandardAvailablePlates
    }

    /// The standard fixed dumbbell set for a unit, or the short set a hotel gym has when `limited`.
    static func standardDumbbells(for unit: WeightUnit, limited: Bool = false) -> [Double] {
        if limited {
            return unit == .kilograms ? kLimitedKgDumbbells : kLimitedDumbbells
        }
        return unit == .kilograms ? kStandardKgDumbbells : kStandardDumbbells
    }

    /// The standard kettlebell set for a unit, used when a profile has none configured.
    static func standardKettlebells(for unit: WeightUnit) -> [Double] {
        unit == .kilograms ? kStandardKgKettlebells : kStandardKettlebells
    }

    /// The heaviest kettlebell a profile can be given.
    static func kettlebellMaxWeight(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 200 : 440
    }

    /// Stored in `selectedBarWeight` when the bar weight is `customBarWeight`.
    static let customBarWeightTag: Double = -1.0

    /// A new profile with the unit's standard equipment numbers.
    static func blank(
        name: String,
        icon: String,
        unit: WeightUnit,
        equipment: Set<Equipment>,
        machines: Set<SpecificMachine>
    ) -> GymProfile {
        GymProfile(
            name: name,
            icon: icon,
            availableEquipment: equipment,
            preferredWeightUnit: unit,
            availableMachines: machines,
            defaultCableConfig: .defaultConfigForUnit(unit),
            dumbbellIncrement: defaultDumbbellIncrement(for: unit),
            dumbbellMinWeight: defaultDumbbellMinWeight(for: unit),
            dumbbellMaxWeight: defaultDumbbellMaxWeight(for: unit),
            defaultAvailablePlates: standardPlates(for: unit),
            selectedBarWeight: defaultBarWeight(for: unit)
        )
    }

    /// The empty bar's weight: the custom weight when the custom tag is selected.
    var barWeight: Double {
        selectedBarWeight == Self.customBarWeightTag ? customBarWeight : selectedBarWeight
    }

    /// The plates for an exercise: its own set if it has one, else the gym default.
    func plates(for exercise: String) -> [AvailablePlate] {
        exercisePlateConfigs[exercise] ?? defaultAvailablePlates
    }

    /// The cable stack for an exercise: its own if it has one, else the gym default.
    func cableConfig(for exercise: String) -> CableMachineConfig {
        cableMachineConfigs[exercise] ?? defaultCableConfig
    }

    /// One exercise's equipment overrides. Reading gives the overrides it has; writing nil or
    /// false removes the entry so the exercise uses the gym default again.
    subscript(exercise name: String) -> ExerciseEquipment {
        get {
            ExerciseEquipment(
                plates: exercisePlateConfigs[name],
                cable: cableMachineConfigs[name],
                machineWeight: exerciseMachineWeights[name],
                isSingleSided: exerciseSingleSided[name] ?? false
            )
        }
        set {
            exercisePlateConfigs[name] = newValue.plates
            cableMachineConfigs[name] = newValue.cable
            exerciseMachineWeights[name] = newValue.machineWeight
            exerciseSingleSided[name] = newValue.isSingleSided ? true : nil
        }
    }

    static func defaultBarWeight(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 20.0 : 45.0
    }

    /// Quick-pick empty bar, sled or carriage weights, including none.
    static func barWeightPresets(for unit: WeightUnit) -> [Double] {
        unit == .kilograms ? [0, 10, 15, 20] : [0, 20, 35, 45]
    }

    /// The range of heaviest dumbbell a profile can be set to.
    static func dumbbellMaxWeightRange(for unit: WeightUnit) -> ClosedRange<Double> {
        unit == .kilograms ? 5...90 : 10...200
    }

    /// The step between choices for the heaviest dumbbell.
    static func dumbbellMaxWeightStep(for unit: WeightUnit) -> Double {
        unit == .kilograms ? 5 : 10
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

    // Custom decoder to handle migration from older saved data without new properties
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? "dumbbell.fill"
        availableEquipment = try container.decode(Set<Equipment>.self, forKey: .availableEquipment)
        preferredWeightUnit = try container.decodeIfPresent(WeightUnit.self, forKey: .preferredWeightUnit) ?? .pounds
        availableMachines = try container.decodeIfPresent(Set<SpecificMachine>.self, forKey: .availableMachines) ?? []
        defaultCableConfig = try container.decode(CableMachineConfig.self, forKey: .defaultCableConfig)
        cableMachineConfigs = try container.decodeIfPresent([String: CableMachineConfig].self, forKey: .cableMachineConfigs) ?? [:]
        dumbbellIncrement = try container.decodeIfPresent(Double.self, forKey: .dumbbellIncrement) ?? 5.0
        dumbbellMinWeight = try container.decodeIfPresent(Double.self, forKey: .dumbbellMinWeight) ?? 5.0
        dumbbellMaxWeight = try container.decodeIfPresent(Double.self, forKey: .dumbbellMaxWeight) ?? 120.0
        availableDumbbells = try container.decodeIfPresent(Set<Double>.self, forKey: .availableDumbbells)
        availableKettlebells = try container.decodeIfPresent([Double].self, forKey: .availableKettlebells)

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
                defaultAvailablePlates = (oldPlates ?? kStandardPlates).map { AvailablePlate(weight: $0, count: 0) }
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
                exercisePlateConfigs = (oldConfigs ?? [:]).mapValues { plates in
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
