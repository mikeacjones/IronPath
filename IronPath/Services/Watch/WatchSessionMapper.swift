import Foundation

/// Converts a phone `Workout` into the session the watch runs, and a finished session back
/// into a `Workout` for history.
///
/// The original workout travels inside the session as an opaque payload, so the result can be
/// rebuilt exactly (exercise metadata, prescriptions, plan slot) without the phone keeping any
/// state about what it sent.
@MainActor
enum WatchSessionMapper {
    enum MappingError: Error {
        case unreadablePayload
    }

    // MARK: - Phone → Watch

    static func session(for workout: Workout, rounding: LoadRounding) throws -> WatchSession {
        let json = try JSONEncoder().encode(workout)
        let payload = try (json as NSData).compressed(using: .lzfse) as Data

        return WatchSession(
            id: workout.id,
            name: workout.name,
            subtitle: subtitle(for: workout),
            weightUnit: workout.weightUnit.abbreviation,
            exercises: workout.exercises
                .sorted { $0.orderIndex < $1.orderIndex }
                .map { exercise(for: $0, unit: workout.weightUnit, rounding: rounding) },
            phonePayload: payload
        )
    }

    private static func subtitle(for workout: Workout) -> String? {
        if workout.isDeload { return "Deload: lighter loads, fewer sets" }
        if let rir = workout.exercises.lazy.compactMap({ $0.prescription?.targetRIR }).first {
            return rir == 0 ? "Take working sets to failure" : "Stop \(rir) reps short of failure"
        }
        return nil
    }

    private static func exercise(for exercise: WorkoutExercise, unit: WeightUnit, rounding: LoadRounding) -> WatchExercise {
        let equipment = exercise.exercise.equipment
        let name = exercise.exercise.name
        let reference = exercise.sets.lazy.compactMap(\.weight).first ?? 0
        let next = rounding.nextWeightUp(from: reference, for: equipment, exerciseName: name)
        let step = next > reference ? next - reference : (unit == .kilograms ? 2.5 : 5)

        var workingNumber = 0
        let warmupCount = exercise.sets.filter { $0.setType == .warmup }.count
        var warmupNumber = 0

        let sets = exercise.sets.map { set -> WatchSet in
            let label: String
            if set.setType == .warmup {
                warmupNumber += 1
                label = warmupCount > 1 ? "Warm-up \(warmupNumber)" : "Warm-up"
            } else {
                workingNumber += 1
                switch set.setType {
                case .dropSet: label = "Set \(workingNumber) · Drop set"
                case .restPause: label = "Set \(workingNumber) · Rest-pause"
                default: label = "Set \(workingNumber)"
                }
            }
            return watchSet(for: set, label: label)
        }

        return WatchExercise(
            id: exercise.id,
            name: name,
            target: exercise.targetSummary,
            note: exercise.prescription?.progressionNote,
            isBodyweight: equipment == .bodyweightOnly && exercise.exercise.specificMachine == nil,
            weightStep: step,
            sets: sets
        )
    }

    private static func watchSet(for set: ExerciseSet, label: String) -> WatchSet {
        let rest = Int(set.restPeriod.rounded())
        switch set.setType {
        case .dropSet:
            if let drops = set.dropSetConfig?.drops, !drops.isEmpty {
                let steps = drops.map { drop in
                    WatchStep(
                        id: drop.id,
                        label: drop.dropNumber == 0 ? "Start" : "Drop \(drop.dropNumber)",
                        targetWeight: drop.targetWeight ?? (drop.dropNumber == 0 ? set.weight : nil),
                        targetReps: drop.targetReps,
                        pauseAfterSeconds: 0
                    )
                }
                return WatchSet(id: set.id, kind: .drop, label: label, restSeconds: rest, steps: steps)
            }
        case .restPause:
            if let config = set.restPauseConfig, !config.miniSets.isEmpty {
                let pause = Int(config.pauseDuration.rounded())
                let steps = config.miniSets.map { mini in
                    WatchStep(
                        id: mini.id,
                        label: mini.miniSetNumber == 0 ? "Initial" : "Pause \(mini.miniSetNumber)",
                        targetWeight: set.weight,
                        targetReps: mini.targetReps,
                        pauseAfterSeconds: pause
                    )
                }
                return WatchSet(id: set.id, kind: .restPause, label: label, restSeconds: rest, steps: steps)
            }
        case .timed:
            let config = set.timedSetConfig
            let step = WatchStep(
                id: set.id,
                targetWeight: config?.addedWeight,
                targetSeconds: Int((config?.targetDuration ?? 30).rounded()),
                pauseAfterSeconds: 0
            )
            return WatchSet(id: set.id, kind: .timed, label: label, restSeconds: rest, steps: [step])
        case .standard, .warmup:
            break
        }

        let step = WatchStep(id: set.id, targetWeight: set.weight, targetReps: set.targetReps, pauseAfterSeconds: 0)
        return WatchSet(id: set.id, kind: set.setType == .warmup ? .warmup : .working, label: label, restSeconds: rest, steps: [step])
    }

    // MARK: - Watch → Phone

    /// The original workout with the watch's logged values applied. Not yet trimmed to logged work.
    static func workout(from session: WatchSession) throws -> Workout {
        guard let json = try? (session.phonePayload as NSData).decompressed(using: .lzfse) as Data,
              var workout = try? JSONDecoder().decode(Workout.self, from: json) else {
            throw MappingError.unreadablePayload
        }

        let watchSets = Dictionary(
            session.exercises.flatMap(\.sets).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for exerciseIndex in workout.exercises.indices {
            for setIndex in workout.exercises[exerciseIndex].sets.indices {
                let id = workout.exercises[exerciseIndex].sets[setIndex].id
                guard let watchSet = watchSets[id] else { continue }
                apply(watchSet, to: &workout.exercises[exerciseIndex].sets[setIndex])
            }
        }

        workout.startedAt = session.startedAt ?? workout.startedAt
        workout.completedAt = session.endedAt ?? Date()
        if let calories = session.activeCalories, calories > 0 {
            workout.estimatedCalories = Int(calories.rounded())
        }
        return workout
    }

    private static func apply(_ watchSet: WatchSet, to set: inout ExerciseSet) {
        let steps = Dictionary(watchSet.steps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        switch set.setType {
        case .standard, .warmup:
            guard let step = steps[set.id], step.isLogged else { return }
            set.weight = step.weight
            set.actualReps = step.reps ?? set.targetReps
            set.completedAt = step.loggedAt

        case .timed:
            guard let step = steps[set.id], step.isLogged else { return }
            if set.timedSetConfig == nil {
                set.timedSetConfig = TimedSetConfig(targetDuration: TimeInterval(step.targetSeconds ?? 30))
            }
            set.timedSetConfig?.actualDuration = TimeInterval(step.seconds ?? step.targetSeconds ?? 0)
            set.timedSetConfig?.addedWeight = step.weight
            set.completedAt = step.loggedAt

        case .dropSet:
            guard var config = set.dropSetConfig else { return }
            for index in config.drops.indices {
                guard let step = steps[config.drops[index].id], step.isLogged else { continue }
                config.drops[index].actualWeight = step.weight
                config.drops[index].actualReps = step.reps ?? config.drops[index].targetReps
                config.drops[index].completedAt = step.loggedAt
            }
            set.dropSetConfig = config
            if let first = config.drops.first, first.isCompleted {
                set.weight = first.actualWeight ?? set.weight
            }
            if config.drops.allSatisfy(\.isCompleted) {
                set.completedAt = config.drops.compactMap(\.completedAt).max()
            }

        case .restPause:
            guard var config = set.restPauseConfig else { return }
            for index in config.miniSets.indices {
                guard let step = steps[config.miniSets[index].id], step.isLogged else { continue }
                config.miniSets[index].actualReps = step.reps ?? config.miniSets[index].targetReps
                config.miniSets[index].completedAt = step.loggedAt
                if index == 0 { set.weight = step.weight ?? set.weight }
            }
            set.restPauseConfig = config
            if config.miniSets.allSatisfy(\.isCompleted) {
                set.completedAt = config.miniSets.compactMap(\.completedAt).max()
            }
        }
    }
}
