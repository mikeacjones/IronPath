import Foundation

/// Turns planned exercises into a startable `Workout` with loads from the progression engine,
/// warm-ups, and intensity techniques as configured.
@MainActor
struct WorkoutBuilder {
    let progression: ProgressionEngine
    let unit: WeightUnit
    /// Recent exposures for an exercise name, newest first.
    let history: (String) -> [ExerciseExposure]

    struct Slot {
        var exercise: Exercise
        var sets: Int
        var scheme: RepScheme
        var targetRIR: Int?
    }

    enum Phase: Equatable {
        case accumulation(isFinalWeek: Bool)
        case deload(lateInWeek: Bool, firstWeekLoads: [String: Double])
    }

    func build(
        name: String,
        slots: [Slot],
        phase: Phase,
        techniques: AdvancedTechniqueSettings,
        programSession: ProgramSessionRef?,
        allowSupersets: Bool
    ) -> Workout {
        var exercises: [WorkoutExercise] = []
        var warmedUpMuscles = Set<MuscleGroup>()
        let isDeload: Bool
        if case .deload = phase { isDeload = true } else { isDeload = false }

        for (index, slot) in slots.enumerated() where slot.sets > 0 {
            let exposures = history(slot.exercise.name)
            let prescription: LoadPrescription
            switch phase {
            case .accumulation:
                prescription = progression.prescribe(exercise: slot.exercise, scheme: slot.scheme, history: exposures, unit: unit)
            case .deload(let lateInWeek, let firstWeekLoads):
                prescription = progression.deloadPrescription(
                    exercise: slot.exercise,
                    scheme: slot.scheme,
                    history: exposures,
                    unit: unit,
                    firstWeekLoad: firstWeekLoads[slot.exercise.lookupKey],
                    lateInWeek: lateInWeek
                )
            }

            var sets: [ExerciseSet] = []
            let primary = slot.exercise.primaryMuscleGroups
            let wantsWarmup: Bool
            switch techniques.warmupSetMode {
            case .disabled: wantsWarmup = false
            case .allowed: wantsWarmup = slot.exercise.isCompound && primary.isDisjoint(with: warmedUpMuscles)
            case .required: wantsWarmup = slot.exercise.isCompound
            }
            if wantsWarmup, !isDeload, let working = prescription.weight, working > 0 {
                sets += warmupSets(for: slot.exercise, workingWeight: working)
                warmedUpMuscles.formUnion(primary)
            }

            let rest = TimeInterval(slot.scheme.restSeconds)
            let technique = intensityTechnique(for: slot.exercise, phase: phase, techniques: techniques, index: index)
            for setIndex in 0..<slot.sets {
                let number = sets.count + 1
                let isLast = setIndex == slot.sets - 1
                if isLast, technique == .dropSet {
                    sets.append(.createDropSet(
                        setNumber: number,
                        targetReps: prescription.reps,
                        weight: prescription.weight,
                        restPeriod: rest,
                        numberOfDrops: 2,
                        dropPercentage: 0.2,
                        equipment: slot.exercise.equipment,
                        exerciseName: slot.exercise.name
                    ))
                } else if isLast, technique == .restPause {
                    sets.append(.createRestPauseSet(
                        setNumber: number,
                        targetReps: prescription.reps,
                        weight: prescription.weight,
                        restPeriod: rest,
                        numberOfPauses: 3,
                        pauseDuration: 15
                    ))
                } else {
                    sets.append(ExerciseSet(
                        setNumber: number,
                        targetReps: prescription.reps,
                        weight: prescription.weight,
                        restPeriod: rest
                    ))
                }
            }

            exercises.append(WorkoutExercise(
                exercise: slot.exercise,
                sets: sets,
                orderIndex: exercises.count,
                prescription: ExercisePrescription(
                    repRangeLower: slot.scheme.lower,
                    repRangeUpper: slot.scheme.upper,
                    targetRIR: slot.targetRIR,
                    progressionNote: prescription.note
                )
            ))
        }

        var groups: [ExerciseGroup] = []
        if allowSupersets && techniques.supersetMode != .disabled {
            groups = antagonistSupersets(for: exercises)
            for group in groups {
                guard let firstIndex = exercises.firstIndex(where: { $0.id == group.exerciseIds[0] }),
                      let secondIndex = exercises.firstIndex(where: { $0.id == group.exerciseIds[1] }) else { continue }
                let partner = exercises.remove(at: secondIndex)
                let insertAt = (secondIndex < firstIndex ? firstIndex - 1 : firstIndex) + 1
                exercises.insert(partner, at: insertAt)
            }
            for index in exercises.indices {
                exercises[index].orderIndex = index
            }
        }

        return Workout(
            name: name,
            exercises: exercises,
            exerciseGroups: groups.isEmpty ? nil : groups,
            isDeload: isDeload,
            weightUnit: unit,
            programSession: programSession
        )
    }

    private func warmupSets(for exercise: Exercise, workingWeight: Double) -> [ExerciseSet] {
        let floor = GymSettings.shared.machineWeight(for: exercise.name, equipment: exercise.equipment)
        var seen = Set<Double>()
        return [(0.5, 8), (0.7, 4)].compactMap { fraction, reps -> ExerciseSet? in
            let raw = max(floor, workingWeight * fraction)
            let weight = progression.rounding.roundToValidWeight(raw, for: exercise.equipment, exerciseName: exercise.name)
            guard weight < workingWeight, seen.insert(weight).inserted else { return nil }
            return ExerciseSet.createWarmupSet(setNumber: 0, targetReps: reps, weight: weight, restPeriod: 60)
        }
        .enumerated()
        .map { offset, set in
            var numbered = set
            numbered.setNumber = offset + 1
            return numbered
        }
    }

    private func intensityTechnique(
        for exercise: Exercise,
        phase: Phase,
        techniques: AdvancedTechniqueSettings,
        index: Int
    ) -> SetType? {
        guard !exercise.isCompound, case .accumulation(let isFinalWeek) = phase else { return nil }
        let dropApplies = techniques.dropSetMode == .required || (techniques.dropSetMode == .allowed && isFinalWeek)
        let restPauseApplies = techniques.restPauseSetMode == .required || (techniques.restPauseSetMode == .allowed && isFinalWeek)
        switch (dropApplies, restPauseApplies) {
        case (true, true): return index.isMultiple(of: 2) ? .dropSet : .restPause
        case (true, false): return .dropSet
        case (false, true): return .restPause
        case (false, false): return nil
        }
    }

    /// Pairs isolation exercises for opposing muscles (biceps/triceps, quads/hamstrings,
    /// chest/back) so they can be alternated to save time.
    private func antagonistSupersets(for exercises: [WorkoutExercise]) -> [ExerciseGroup] {
        let pairs: [(MuscleGroup, MuscleGroup)] = [(.biceps, .triceps), (.quads, .hamstrings), (.chest, .back)]
        var used = Set<UUID>()
        var groups: [ExerciseGroup] = []
        for (first, second) in pairs {
            guard let a = exercises.first(where: { !$0.exercise.isCompound && !used.contains($0.id) && $0.exercise.primaryMuscleGroups.contains(first) }),
                  let b = exercises.first(where: { !$0.exercise.isCompound && !used.contains($0.id) && $0.exercise.primaryMuscleGroups.contains(second) }),
                  a.sets.filter({ $0.setType != .warmup }).count == b.sets.filter({ $0.setType != .warmup }).count else { continue }
            used.formUnion([a.id, b.id])
            let rest = max(a.sets.first?.restPeriod ?? 90, b.sets.first?.restPeriod ?? 90)
            groups.append(ExerciseGroup(groupType: .superset, exerciseIds: [a.id, b.id], restBetweenExercises: 0, restAfterGroup: rest))
        }
        return groups
    }
}
