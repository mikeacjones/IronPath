import Foundation

/// What the user can train with and wants to train.
struct TrainingEnvironment {
    var availableEquipment: Set<Equipment>
    var availableMachines: Set<SpecificMachine>
    var customEquipmentIDs: Set<UUID>
    var experience: FitnessLevel
    var preference: (String) -> ExerciseSuggestionPreference

    static func current(profile: UserProfile?) -> TrainingEnvironment {
        let gym = GymProfileManager.shared.activeProfile
        return TrainingEnvironment(
            availableEquipment: gym?.availableEquipment ?? profile?.availableEquipment ?? Set(Equipment.allCases),
            availableMachines: gym?.availableMachines ?? [],
            customEquipmentIDs: Set(CustomEquipmentStore.shared.customEquipment.map(\.id)),
            experience: profile?.fitnessLevel ?? .intermediate,
            preference: { ExercisePreferenceManager.shared.getPreference(for: $0) }
        )
    }
}

/// Picks exercises with a high stimulus-to-fatigue ratio (SFR) for a muscle.
///
/// Scoring favors stable, targeted movements (machines, cables, supported dumbbell work)
/// and the user's preferred exercises, and penalizes high-fatigue or skill-limited lifts.
/// Selection is deterministic for a given seed so a mesocycle keeps the same exercises,
/// while a new seed rotates them for the next mesocycle.
struct ExerciseSelector {
    let candidates: [Exercise]
    let environment: TrainingEnvironment

    init(candidates: [Exercise], environment: TrainingEnvironment) {
        self.candidates = candidates
        self.environment = environment
    }

    @MainActor
    static func standard(environment: TrainingEnvironment) -> ExerciseSelector {
        ExerciseSelector(
            candidates: ExerciseDatabase.shared.exercises + CustomExerciseStore.shared.exercises,
            environment: environment
        )
    }

    private static let compoundFirstMuscles: Set<MuscleGroup> = [.chest, .back, .quads]

    private static let excludedKeywords = [
        "running", "cycling", "jump rope", "battle rope", "slam", "throw", "chest pass", "wall ball",
        "snatch", "clean", "swing", "jump", "burpee", "mountain climber", "get-up", "farmer",
        "push press", "renegade", "plank roll", "dragon flag", "21s", "behind the neck", "upright row"
    ]

    /// Free-weight movements performed on a bench, which the exercise data doesn't list as equipment.
    private static let benchKeywords = [
        "bench press", "incline", "decline", "chest supported", "preacher", "hip thrust", "skull",
        "seated", "dumbbell flyes", "spider", "jm press"
    ]

    static func needsBench(_ exercise: Exercise) -> Bool {
        guard exercise.specificMachine == nil, exercise.customEquipmentId == nil,
              [.barbell, .dumbbells, .kettlebells, .bodyweightOnly].contains(exercise.equipment) else { return false }
        let name = exercise.lookupKey
        return benchKeywords.contains { name.contains($0) }
    }

    func isEligible(_ exercise: Exercise) -> Bool {
        let name = exercise.lookupKey
        if Self.excludedKeywords.contains(where: { name.contains($0) }) { return false }
        if environment.preference(exercise.name) == .doNotSuggest { return false }
        if let customID = exercise.customEquipmentId {
            if !environment.customEquipmentIDs.contains(customID) { return false }
        } else if let machine = exercise.specificMachine {
            if !environment.availableMachines.contains(machine) { return false }
        } else if exercise.equipment != .bodyweightOnly && !environment.availableEquipment.contains(exercise.equipment) {
            return false
        }
        if Self.needsBench(exercise) && !environment.availableEquipment.contains(.bench) { return false }
        if environment.experience == .beginner && exercise.difficulty == .advanced {
            return false
        }
        if exercise.movementPattern == .carry { return false }
        return true
    }

    /// SFR-oriented score for training `muscle` in a session that also trains `sessionMuscles`.
    func score(_ exercise: Exercise, for muscle: MuscleGroup, sessionMuscles: Set<MuscleGroup>) -> Double {
        var score = 5.0
        let name = exercise.lookupKey

        if exercise.specificMachine != nil || [.cables, .smithMachine, .legPress].contains(exercise.equipment) || name.contains("machine") || name.contains("hammer strength") {
            score += 2
        } else if exercise.equipment == .dumbbells {
            score += 1
        } else if exercise.equipment == .barbell || exercise.equipment == .squat || exercise.equipment == .trapBar {
            score += [.chest, .back, .quads].contains(muscle) ? 1 : 0
        } else if [.kettlebells, .medicineBall, .resistanceBands].contains(exercise.equipment) {
            score -= 2
        }

        if exercise.primaryMuscleGroups.count == 1 { score += 1 }
        if exercise.primaryMuscleGroups.count > 2 { score -= 1.5 }

        // Heavy, systemically fatiguing pulls from the floor have poor SFR for hypertrophy.
        if exercise.movementPattern == .hipHinge && !name.contains("romanian") && !name.contains("good morning") && !name.contains("back extension") {
            score -= 2.5
        }
        if exercise.movementPattern == .isometric || exercise.movementPattern == .rotational {
            score -= muscle == .abs || muscle == .obliques ? 1 : 3
        }
        if exercise.isUnilateral { score -= 0.5 }
        if exercise.supportsTiming && exercise.movementPattern == .isometric { score -= 1 }
        if name.contains("front raise") { score -= 3 }
        if name.contains("push-up") || name.contains("diamond") { score -= 1 }
        if name.contains("shrug") && muscle != .traps { score -= 3 }
        if name.contains("assisted") && environment.experience != .beginner { score -= 3 }

        switch environment.experience {
        case .beginner where exercise.difficulty == .intermediate && exercise.equipment == .barbell: score -= 0.5
        case .intermediate where exercise.difficulty == .advanced: score -= 1
        default: break
        }

        // Shoulder work on pull days should be rear delts; on push days side delts.
        if muscle == .shoulders {
            let rearDelt = name.contains("rear") || name.contains("face pull") || name.contains("reverse pec") || name.contains("reverse cable")
            let sideDelt = name.contains("lateral") || name.contains("lu raise")
            let pullDay = sessionMuscles.contains(.back) && !sessionMuscles.contains(.chest)
            let pushDay = sessionMuscles.contains(.chest) && !sessionMuscles.contains(.back)
            if pullDay { score += rearDelt ? 3 : -2 }
            if pushDay { score += sideDelt ? 2 : (rearDelt ? -1 : 0) }
            if !pullDay && !pushDay && sideDelt { score += 1.5 }
        }

        switch environment.preference(exercise.name) {
        case .preferMore: score += 3
        case .preferLess: score -= 3
        case .normal, .doNotSuggest: break
        }

        return score
    }

    /// Picks `count` exercises for a muscle, avoiding names in `excluding` and spreading
    /// across movement patterns and equipment.
    func select(
        count: Int,
        for muscle: MuscleGroup,
        sessionMuscles: Set<MuscleGroup>,
        excluding: Set<String>,
        avoidIfPossible: Set<String> = [],
        seed: Int
    ) -> [Exercise] {
        guard count > 0 else { return [] }
        let pool = candidates.filter {
            $0.primaryMuscleGroups.contains(muscle) && !excluding.contains($0.lookupKey) && isEligible($0)
        }

        var chosen: [Exercise] = []
        var remaining = pool
        while chosen.count < count, !remaining.isEmpty {
            let best = remaining.max { lhs, rhs in
                rankedScore(lhs, muscle: muscle, sessionMuscles: sessionMuscles, chosen: chosen, avoid: avoidIfPossible, seed: seed)
                    < rankedScore(rhs, muscle: muscle, sessionMuscles: sessionMuscles, chosen: chosen, avoid: avoidIfPossible, seed: seed)
            }
            guard let best else { break }
            chosen.append(best)
            remaining.removeAll { $0.lookupKey == best.lookupKey }
        }
        return chosen
    }

    private func rankedScore(
        _ exercise: Exercise,
        muscle: MuscleGroup,
        sessionMuscles: Set<MuscleGroup>,
        chosen: [Exercise],
        avoid: Set<String>,
        seed: Int
    ) -> Double {
        var value = score(exercise, for: muscle, sessionMuscles: sessionMuscles)
        // Big muscles should anchor on a compound lift before isolation work is added.
        if chosen.isEmpty && Self.compoundFirstMuscles.contains(muscle) {
            value += exercise.isCompound ? 2.5 : -1.5
        }
        if chosen.contains(where: { $0.movementPattern == exercise.movementPattern }) { value -= 2.5 }
        if chosen.contains(where: { $0.equipment == exercise.equipment }) { value -= 1 }
        if avoid.contains(exercise.lookupKey) { value -= 2 }
        // Stable tie-breaker that changes with the seed, so mesocycles rotate exercises.
        value += Self.jitter(exercise.lookupKey, seed: seed) * 1.75
        return value
    }

    /// Deterministic pseudo-random value in [0, 1) for a name and seed.
    static func jitter(_ key: String, seed: Int) -> Double {
        var hash: UInt64 = 1469598103934665603 ^ UInt64(bitPattern: Int64(seed &* 2654435761))
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        hash ^= hash >> 33
        hash = hash &* 0xff51afd7ed558ccd
        hash ^= hash >> 33
        return Double(hash % 10_000) / 10_000
    }
}
