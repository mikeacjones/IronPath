import Foundation

/// A complete workout session
struct Workout: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var exercises: [WorkoutExercise]
    var exerciseGroups: [ExerciseGroup]? // Optional groupings (supersets, circuits, etc.)
    var createdAt: Date
    var startedAt: Date?
    var completedAt: Date?
    var notes: String
    var isDeload: Bool // Deload/recovery workout: excluded from progression and PRs
    var estimatedCalories: Int?
    var weightUnit: WeightUnit // Unit used for all weights in this workout
    /// The training plan session this workout was generated from, if any.
    var programSession: ProgramSessionRef?

    var duration: TimeInterval? {
        guard let start = startedAt, let completed = completedAt else { return nil }
        return completed.timeIntervalSince(start)
    }

    var isCompleted: Bool {
        completedAt != nil
    }

    var totalVolume: Double {
        exercises.reduce(0) { total, exercise in
            total + exercise.totalVolume
        }
    }

    /// Check if this workout contains any exercise groups
    var hasGroups: Bool {
        guard let groups = exerciseGroups else { return false }
        return !groups.isEmpty
    }

    init(
        id: UUID = UUID(),
        name: String,
        exercises: [WorkoutExercise] = [],
        exerciseGroups: [ExerciseGroup]? = nil,
        createdAt: Date = Date(),
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        notes: String = "",
        isDeload: Bool = false,
        estimatedCalories: Int? = nil,
        weightUnit: WeightUnit = .pounds,
        programSession: ProgramSessionRef? = nil
    ) {
        self.id = id
        self.name = name
        self.exercises = exercises
        self.exerciseGroups = exerciseGroups
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.notes = notes
        self.isDeload = isDeload
        self.estimatedCalories = estimatedCalories
        self.weightUnit = weightUnit
        self.programSession = programSession
    }

    // MARK: - Codable (backward compatibility)

    private enum CodingKeys: String, CodingKey {
        case id, name, exercises, exerciseGroups
        case createdAt, startedAt, completedAt, notes
        case isDeload, estimatedCalories
        case weightUnit, programSession
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Workout"
        exercises = try container.decodeIfPresent(LossyArray<WorkoutExercise>.self, forKey: .exercises)?.elements ?? []
        exerciseGroups = try container.decodeIfPresent(LossyArray<ExerciseGroup>.self, forKey: .exerciseGroups)?.elements
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date.distantPast
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        isDeload = try container.decodeIfPresent(Bool.self, forKey: .isDeload) ?? false
        estimatedCalories = try container.decodeIfPresent(Int.self, forKey: .estimatedCalories)
        // Migration: Default to pounds for existing workouts without weightUnit
        weightUnit = try container.decodeIfPresent(WeightUnit.self, forKey: .weightUnit) ?? .pounds
        programSession = try? container.decodeIfPresent(ProgramSessionRef.self, forKey: .programSession)
    }
}

/// Links a workout to the plan session that generated it.
struct ProgramSessionRef: Codable, Hashable {
    var planID: UUID
    var mesocycle: Int
    /// Zero-based week within the mesocycle. The final week is the deload.
    var week: Int
    /// Zero-based session index within the week.
    var day: Int
}

/// What the plan asked for on an exercise, shown during the workout.
struct ExercisePrescription: Codable, Hashable {
    var repRangeLower: Int
    var repRangeUpper: Int
    /// Reps in reserve to stop each working set at.
    var targetRIR: Int?
    /// Plain-language reason for the suggested load (e.g. "Hit 12 reps on all sets last time").
    var progressionNote: String?

    var repRangeText: String {
        repRangeLower == repRangeUpper ? "\(repRangeLower)" : "\(repRangeLower)–\(repRangeUpper)"
    }
}

extension WorkoutExercise {
    /// One-line target, e.g. "3 sets × 8–12 reps + 2 warm-up · 2 RIR".
    var targetSummary: String {
        let working = sets.filter { $0.setType != .warmup }
        let warmups = sets.count - working.count
        let reps = prescription.map(\.repRangeText) ?? "\(working.first?.targetReps ?? sets.first?.targetReps ?? 0)"
        var text = "\(working.count) \(working.count == 1 ? "set" : "sets") × \(reps) reps"
        if warmups > 0 { text += " + \(warmups) warm-up" }
        if let rir = prescription?.targetRIR { text += " · \(rir) RIR" }
        return text
    }
}

/// An exercise within a workout with its sets
struct WorkoutExercise: Codable, Identifiable, Hashable {
    let id: UUID
    var exercise: Exercise
    var sets: [ExerciseSet]
    var orderIndex: Int
    var notes: String
    var isTimedMode: Bool // Whether this exercise instance is in timed mode
    var prescription: ExercisePrescription?

    var totalVolume: Double {
        let baseVolume = sets.reduce(0) { total, set in
            total + set.totalVolume
        }
        return baseVolume * exercise.multiplier
    }

    var isCompleted: Bool {
        sets.allSatisfy { $0.isCompleted }
    }

    init(
        id: UUID = UUID(),
        exercise: Exercise,
        sets: [ExerciseSet] = [],
        orderIndex: Int,
        notes: String = "",
        isTimedMode: Bool = false,
        prescription: ExercisePrescription? = nil
    ) {
        self.id = id
        self.exercise = exercise
        self.sets = sets
        self.orderIndex = orderIndex
        self.notes = notes
        self.isTimedMode = isTimedMode
        self.prescription = prescription
    }

    private enum CodingKeys: String, CodingKey {
        case id, exercise, sets, orderIndex, notes, isTimedMode, prescription
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        exercise = try container.decode(Exercise.self, forKey: .exercise)
        sets = try container.decodeIfPresent(LossyArray<ExerciseSet>.self, forKey: .sets)?.elements ?? []
        orderIndex = try container.decodeIfPresent(Int.self, forKey: .orderIndex) ?? 0
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        isTimedMode = try container.decodeIfPresent(Bool.self, forKey: .isTimedMode) ?? false
        prescription = try? container.decodeIfPresent(ExercisePrescription.self, forKey: .prescription)
    }
}

/// A single set of an exercise
struct ExerciseSet: Codable, Identifiable, Hashable {
    let id: UUID
    var setNumber: Int
    var setType: SetType
    var targetReps: Int
    var actualReps: Int?
    var weight: Double? // in pounds or kg
    var restPeriod: TimeInterval // seconds
    var completedAt: Date?

    // Advanced set type configurations
    var dropSetConfig: DropSetConfig?
    var restPauseConfig: RestPauseConfig?
    var timedSetConfig: TimedSetConfig?

    var isCompleted: Bool {
        switch setType {
        case .standard, .warmup:
            return actualReps != nil && completedAt != nil
        case .dropSet:
            // Drop set is complete when all drops are completed
            guard let config = dropSetConfig else { return actualReps != nil && completedAt != nil }
            return config.drops.allSatisfy { $0.isCompleted }
        case .restPause:
            // Rest-pause is complete when all mini-sets are completed
            guard let config = restPauseConfig else { return actualReps != nil && completedAt != nil }
            return config.miniSets.allSatisfy { $0.isCompleted }
        case .timed:
            // Timed set is complete when actualDuration is recorded
            guard let config = timedSetConfig else { return false }
            return config.actualDuration != nil && completedAt != nil
        }
    }

    /// Total actual reps for this set (accounting for drop sets and rest-pause)
    var totalActualReps: Int {
        switch setType {
        case .standard, .warmup:
            return actualReps ?? 0
        case .dropSet:
            return dropSetConfig?.drops.compactMap { $0.actualReps }.reduce(0, +) ?? actualReps ?? 0
        case .restPause:
            return restPauseConfig?.totalActualReps ?? actualReps ?? 0
        case .timed:
            return 0 // Timed sets don't use reps
        }
    }

    /// Total volume (weight × reps) for this set. Warm-ups and unfinished sets don't count.
    var totalVolume: Double {
        switch setType {
        case .warmup:
            return 0
        case .standard:
            guard isCompleted else { return 0 }
            return (weight ?? 0) * Double(actualReps ?? 0)
        case .dropSet:
            guard let config = dropSetConfig else { return (weight ?? 0) * Double(actualReps ?? 0) }
            return config.drops.reduce(0) { total, drop in
                let w = drop.actualWeight ?? drop.targetWeight ?? 0
                let r = drop.actualReps ?? 0
                return total + (w * Double(r))
            }
        case .restPause:
            // Rest-pause uses same weight for all mini-sets
            guard let config = restPauseConfig else { return (weight ?? 0) * Double(actualReps ?? 0) }
            return (weight ?? 0) * Double(config.totalActualReps)
        case .timed:
            // Timed sets: volume = addedWeight × (duration in minutes)
            guard let config = timedSetConfig else { return 0 }
            let durationMinutes = (config.actualDuration ?? 0) / 60.0
            let addedWeight = config.addedWeight ?? 0
            return addedWeight * durationMinutes
        }
    }

    /// Mark a set as completed for manually entered historical workouts.
    /// Timed sets complete through actualDuration; rep-based sets complete through actualReps.
    mutating func completeForHistoricalEntry(at date: Date) {
        switch setType {
        case .timed:
            let targetDuration = timedSetConfig?.targetDuration ?? 30
            if timedSetConfig == nil {
                timedSetConfig = TimedSetConfig(targetDuration: targetDuration)
            }
            if timedSetConfig?.actualDuration == nil {
                timedSetConfig?.actualDuration = targetDuration
            }
            actualReps = nil
        case .standard, .warmup, .dropSet, .restPause:
            if actualReps == nil {
                actualReps = targetReps
            }
        }

        completedAt = date
    }

    init(
        id: UUID = UUID(),
        setNumber: Int,
        setType: SetType = .standard,
        targetReps: Int,
        actualReps: Int? = nil,
        weight: Double? = nil,
        restPeriod: TimeInterval = 90,
        completedAt: Date? = nil,
        dropSetConfig: DropSetConfig? = nil,
        restPauseConfig: RestPauseConfig? = nil,
        timedSetConfig: TimedSetConfig? = nil
    ) {
        self.id = id
        self.setNumber = setNumber
        self.setType = setType
        self.targetReps = targetReps
        self.actualReps = actualReps
        self.weight = weight
        self.restPeriod = restPeriod
        self.completedAt = completedAt
        self.dropSetConfig = dropSetConfig
        self.restPauseConfig = restPauseConfig
        self.timedSetConfig = timedSetConfig
    }

    private enum CodingKeys: String, CodingKey {
        case id, setNumber, setType, targetReps, actualReps, weight, restPeriod, completedAt
        case dropSetConfig, restPauseConfig, timedSetConfig
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        setNumber = try container.decodeIfPresent(Int.self, forKey: .setNumber) ?? 1
        setType = try container.decodeIfPresent(SetType.self, forKey: .setType) ?? .standard
        targetReps = try container.decodeIfPresent(Int.self, forKey: .targetReps) ?? 0
        actualReps = try container.decodeIfPresent(Int.self, forKey: .actualReps)
        weight = try container.decodeIfPresent(Double.self, forKey: .weight)
        restPeriod = try container.decodeIfPresent(TimeInterval.self, forKey: .restPeriod) ?? 90
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        dropSetConfig = try? container.decodeIfPresent(DropSetConfig.self, forKey: .dropSetConfig)
        restPauseConfig = try? container.decodeIfPresent(RestPauseConfig.self, forKey: .restPauseConfig)
        timedSetConfig = try? container.decodeIfPresent(TimedSetConfig.self, forKey: .timedSetConfig)
    }
}
