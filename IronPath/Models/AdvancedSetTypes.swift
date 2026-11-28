import Foundation

// MARK: - Set Type Enum

/// Types of sets supported by the app
enum SetType: String, Codable, CaseIterable, Hashable {
    case standard = "Standard"
    case warmup = "Warmup"
    case dropSet = "Drop Set"
    case restPause = "Rest-Pause"
    case timed = "Timed"

    var displayName: String { rawValue }

    var shortName: String {
        switch self {
        case .standard: return "STD"
        case .warmup: return "W"
        case .dropSet: return "DROP"
        case .restPause: return "RP"
        case .timed: return "TIME"
        }
    }

    var iconName: String {
        switch self {
        case .standard: return "circle.fill"
        case .warmup: return "flame"
        case .dropSet: return "arrow.down.circle.fill"
        case .restPause: return "pause.circle.fill"
        case .timed: return "timer"
        }
    }

    var description: String {
        switch self {
        case .standard:
            return "Regular working set"
        case .warmup:
            return "Lighter weight to prepare muscles"
        case .dropSet:
            return "Reduce weight immediately after failure and continue"
        case .restPause:
            return "Brief rest (10-20s) then continue with same weight"
        case .timed:
            return "Perform exercise for a target duration instead of reps"
        }
    }

    var color: String {
        switch self {
        case .standard: return "blue"
        case .warmup: return "orange"
        case .dropSet: return "purple"
        case .restPause: return "green"
        case .timed: return "cyan"
        }
    }
}

// MARK: - Drop Set Configuration

/// Configuration for a drop set (multiple weight reductions within one set)
struct DropSetConfig: Codable, Hashable {
    /// Number of drops (weight reductions) in this set
    var numberOfDrops: Int

    /// Percentage to reduce weight by on each drop (e.g., 0.2 = 20% reduction)
    var dropPercentage: Double

    /// Completed drops with actual weights and reps
    var drops: [DropSetEntry]

    init(numberOfDrops: Int = 2, dropPercentage: Double = 0.2, drops: [DropSetEntry] = []) {
        self.numberOfDrops = numberOfDrops
        self.dropPercentage = dropPercentage
        self.drops = drops
    }

    /// Calculate suggested weights for drops based on starting weight (legacy - uses simple percentage)
    func suggestedWeights(startingWeight: Double) -> [Double] {
        var weights: [Double] = [startingWeight]
        var currentWeight = startingWeight

        for _ in 0..<numberOfDrops {
            currentWeight = currentWeight * (1 - dropPercentage)
            // Round to nearest 2.5 lbs for practical weight selection
            currentWeight = (currentWeight / 2.5).rounded() * 2.5
            weights.append(max(currentWeight, 5)) // Minimum 5 lbs
        }

        return weights
    }

    /// Calculate suggested weights for drops based on available equipment
    /// This ensures drop weights are actual loadable weights the user can select
    func suggestedWeights(startingWeight: Double, on station: EquipmentLoad.Station) -> [Double] {
        // Fall back to percentage-based if the equipment has no known loadable weights
        guard station.isConstrained else {
            return suggestedWeights(startingWeight: startingWeight)
        }

        let stepSize = Self.dropStepSize(on: station)
        var current = station.nearest(to: startingWeight)
        var weights: [Double] = [current]

        for _ in 0..<numberOfDrops {
            for _ in 0..<stepSize {
                guard let lower = station.next(below: current) else { break }
                current = lower
            }
            weights.append(current)

            // Stop if we've hit the minimum
            if station.next(below: current) == nil { break }
        }

        return weights
    }

    /// How many loadable weights each drop steps down by
    /// For smaller sets (like limited hotel gym), step 1-2 weights; for full sets, step 3
    private static func dropStepSize(on station: EquipmentLoad.Station) -> Int {
        // Only whether there are at most 10, at most 20, or more loadable weights matters
        var count = 1
        var weight = station.nearest(to: 0)
        while count <= 20, let next = station.next(above: weight) {
            weight = next
            count += 1
        }
        if count <= 10 { return 1 }
        if count <= 20 { return 2 }
        return 3
    }
}

/// A single drop within a drop set
struct DropSetEntry: Codable, Identifiable, Hashable {
    let id: UUID
    var dropNumber: Int // 0 = initial weight, 1 = first drop, etc.
    var targetWeight: Double?
    var actualWeight: Double?
    var targetReps: Int
    var actualReps: Int?
    var completedAt: Date?

    var isCompleted: Bool {
        actualReps != nil && completedAt != nil
    }

    init(
        id: UUID = UUID(),
        dropNumber: Int,
        targetWeight: Double? = nil,
        actualWeight: Double? = nil,
        targetReps: Int = 8,
        actualReps: Int? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.dropNumber = dropNumber
        self.targetWeight = targetWeight
        self.actualWeight = actualWeight
        self.targetReps = targetReps
        self.actualReps = actualReps
        self.completedAt = completedAt
    }
}

// MARK: - Rest-Pause Configuration

/// Configuration for a rest-pause set
struct RestPauseConfig: Codable, Hashable {
    /// Number of mini-sets after the initial set
    var numberOfPauses: Int

    /// Rest duration between mini-sets (typically 10-20 seconds)
    var pauseDuration: TimeInterval

    /// Completed mini-sets
    var miniSets: [RestPauseMiniSet]

    init(numberOfPauses: Int = 2, pauseDuration: TimeInterval = 15, miniSets: [RestPauseMiniSet] = []) {
        self.numberOfPauses = numberOfPauses
        self.pauseDuration = pauseDuration
        self.miniSets = miniSets
    }

    /// Total reps across all mini-sets
    var totalActualReps: Int {
        miniSets.compactMap { $0.actualReps }.reduce(0, +)
    }
}

/// A mini-set within a rest-pause set
struct RestPauseMiniSet: Codable, Identifiable, Hashable {
    let id: UUID
    var miniSetNumber: Int // 0 = initial set, 1 = first pause set, etc.
    var targetReps: Int
    var actualReps: Int?
    var completedAt: Date?

    var isCompleted: Bool {
        actualReps != nil && completedAt != nil
    }

    init(
        id: UUID = UUID(),
        miniSetNumber: Int,
        targetReps: Int = 4,
        actualReps: Int? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.miniSetNumber = miniSetNumber
        self.targetReps = targetReps
        self.actualReps = actualReps
        self.completedAt = completedAt
    }
}

// MARK: - Timed Set Configuration

/// Configuration for a timed set (duration-based exercises like planks)
struct TimedSetConfig: Codable, Hashable {
    /// Target duration in seconds
    var targetDuration: TimeInterval

    /// Actual duration achieved in seconds
    var actualDuration: TimeInterval?

    /// Added weight for weighted variations (e.g., weighted plank)
    var addedWeight: Double?

    init(targetDuration: TimeInterval, actualDuration: TimeInterval? = nil, addedWeight: Double? = nil) {
        self.targetDuration = targetDuration
        self.actualDuration = actualDuration
        self.addedWeight = addedWeight
    }
}

// MARK: - Helper Extensions

extension ExerciseSet {
    /// Create a drop set with default configuration (legacy - uses percentage-based drops)
    static func createDropSet(
        setNumber: Int,
        targetReps: Int = 8,
        weight: Double? = nil,
        restPeriod: TimeInterval = 90,
        numberOfDrops: Int = 2,
        dropPercentage: Double = 0.2
    ) -> ExerciseSet {
        var dropConfig = DropSetConfig(numberOfDrops: numberOfDrops, dropPercentage: dropPercentage)

        // Pre-populate drops
        for i in 0...(numberOfDrops) {
            let suggestedWeight: Double?
            if let w = weight {
                let weights = dropConfig.suggestedWeights(startingWeight: w)
                suggestedWeight = weights[safe: i]
            } else {
                suggestedWeight = nil
            }

            dropConfig.drops.append(DropSetEntry(
                dropNumber: i,
                targetWeight: suggestedWeight,
                targetReps: targetReps
            ))
        }

        return ExerciseSet(
            setNumber: setNumber,
            setType: .dropSet,
            targetReps: targetReps,
            weight: weight,
            restPeriod: restPeriod,
            dropSetConfig: dropConfig
        )
    }

    /// Create a drop set with equipment-aware weight calculation
    /// This ensures drop weights are actual valid weights available at the gym
    static func createDropSet(
        setNumber: Int,
        targetReps: Int = 8,
        weight: Double? = nil,
        restPeriod: TimeInterval = 90,
        numberOfDrops: Int = 2,
        dropPercentage: Double = 0.2,
        equipment: Equipment,
        exerciseName: String,
        load: EquipmentLoad
    ) -> ExerciseSet {
        let station = load.on(equipment, exercise: exerciseName)
        var dropConfig = DropSetConfig(numberOfDrops: numberOfDrops, dropPercentage: dropPercentage)

        // Pre-populate drops using equipment-aware weight calculation
        for i in 0...(numberOfDrops) {
            let suggestedWeight: Double?
            if let w = weight {
                let weights = dropConfig.suggestedWeights(startingWeight: w, on: station)
                suggestedWeight = weights[safe: i]
            } else {
                suggestedWeight = nil
            }

            dropConfig.drops.append(DropSetEntry(
                dropNumber: i,
                targetWeight: suggestedWeight,
                targetReps: targetReps
            ))
        }

        return ExerciseSet(
            setNumber: setNumber,
            setType: .dropSet,
            targetReps: targetReps,
            weight: weight,
            restPeriod: restPeriod,
            dropSetConfig: dropConfig
        )
    }

    /// Create a rest-pause set with default configuration
    static func createRestPauseSet(
        setNumber: Int,
        targetReps: Int = 8,
        weight: Double? = nil,
        restPeriod: TimeInterval = 90,
        numberOfPauses: Int = 2,
        pauseDuration: TimeInterval = 15
    ) -> ExerciseSet {
        var restPauseConfig = RestPauseConfig(numberOfPauses: numberOfPauses, pauseDuration: pauseDuration)

        // Pre-populate mini-sets (initial set + pauses)
        // Initial set targets full reps, subsequent sets target fewer
        restPauseConfig.miniSets.append(RestPauseMiniSet(miniSetNumber: 0, targetReps: targetReps))
        for i in 1...numberOfPauses {
            restPauseConfig.miniSets.append(RestPauseMiniSet(miniSetNumber: i, targetReps: max(targetReps / 2, 2)))
        }

        return ExerciseSet(
            setNumber: setNumber,
            setType: .restPause,
            targetReps: targetReps,
            weight: weight,
            restPeriod: restPeriod,
            restPauseConfig: restPauseConfig
        )
    }

    /// Create a warmup set
    static func createWarmupSet(
        setNumber: Int,
        targetReps: Int = 10,
        weight: Double? = nil,
        restPeriod: TimeInterval = 60
    ) -> ExerciseSet {
        ExerciseSet(
            setNumber: setNumber,
            setType: .warmup,
            targetReps: targetReps,
            weight: weight,
            restPeriod: restPeriod
        )
    }

    /// Create a timed set
    static func createTimedSet(
        setNumber: Int,
        targetDuration: TimeInterval = 30,
        addedWeight: Double? = nil,
        restPeriod: TimeInterval = 90
    ) -> ExerciseSet {
        ExerciseSet(
            setNumber: setNumber,
            setType: .timed,
            targetReps: 0, // Not used for timed sets
            restPeriod: restPeriod,
            timedSetConfig: TimedSetConfig(
                targetDuration: targetDuration,
                addedWeight: addedWeight
            )
        )
    }
}

// MARK: - Array Safe Subscript

extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
