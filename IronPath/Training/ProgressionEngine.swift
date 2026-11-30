import Foundation

/// Equipment-aware load rounding. `GymSettings` provides the real implementation.
@MainActor
protocol LoadRounding {
    func nextWeightUp(from weight: Double, for equipment: Equipment, exerciseName: String?) -> Double
    func weightAtOrBelow(_ weight: Double, for equipment: Equipment, exerciseName: String?) -> Double
    func roundToValidWeight(_ weight: Double, for equipment: Equipment, exerciseName: String?) -> Double
}

extension GymSettings: LoadRounding {}

/// One logged instance of an exercise.
struct ExerciseExposure {
    var exercise: WorkoutExercise
    var unit: WeightUnit
    var date: Date
    var isDeload: Bool
    var programSession: ProgramSessionRef?

    /// Completed working sets (warmups excluded) as (weight in `targetUnit`, reps).
    func workingSets(in targetUnit: WeightUnit) -> [(weight: Double, reps: Int)] {
        exercise.sets
            .filter { $0.isCompleted && $0.setType != .warmup && $0.setType != .timed }
            .map { set in
                let weight = set.weight.map { WeightUnit.convert($0, from: unit, to: targetUnit) } ?? 0
                return (weight, set.setType == .standard ? (set.actualReps ?? 0) : set.totalActualReps)
            }
    }

    /// Best estimated one-rep max (Epley); bodyweight sets use reps alone.
    func bestPerformance(in targetUnit: WeightUnit) -> Double? {
        let sets = workingSets(in: targetUnit).filter { $0.reps > 0 }
        guard !sets.isEmpty else { return nil }
        return sets.map { $0.weight > 0 ? $0.weight * (1 + Double($0.reps) / 30) : Double($0.reps) }.max()
    }
}

struct LoadPrescription: Equatable {
    var weight: Double?
    var reps: Int
    var note: String
}

/// Double progression: add reps within the range until every working set reaches the top,
/// then add the smallest available load and return to the bottom of the range.
@MainActor
struct ProgressionEngine {
    let rounding: LoadRounding

    func prescribe(
        exercise: Exercise,
        scheme: RepScheme,
        history: [ExerciseExposure],
        unit: WeightUnit
    ) -> LoadPrescription {
        let lower = scheme.lower
        let upper = scheme.upper

        guard let last = history.first(where: { !$0.isDeload }) else {
            if exercise.equipment == .bodyweightOnly && exercise.specificMachine == nil {
                return LoadPrescription(
                    weight: nil,
                    reps: min(upper, lower + 2),
                    note: "First time: use your bodyweight and log the reps you get"
                )
            }
            return LoadPrescription(
                weight: nil,
                reps: min(upper, lower + 2),
                note: "First time: pick a weight you could lift for about \(min(upper, lower + 2) + 2) reps"
            )
        }

        let sets = last.workingSets(in: unit)
        guard !sets.isEmpty else {
            return LoadPrescription(weight: nil, reps: lower, note: "No completed sets last time")
        }

        let topWeight = sets.map(\.weight).max() ?? 0
        let topSets = sets.filter { abs($0.weight - topWeight) < 0.01 }
        let minReps = topSets.map(\.reps).min() ?? 0
        let maxReps = topSets.map(\.reps).max() ?? 0

        if topWeight <= 0 {
            let target = max(lower, maxReps + 1)
            return LoadPrescription(weight: nil, reps: target, note: "Last time: \(maxReps) reps. Aim for one more.")
        }

        let name = exercise.name
        let equipment = exercise.equipment
        let lastText = "\(WeightConverter.format(topWeight, unit: unit, includeUnit: true)) × \(minReps)"

        if minReps >= upper {
            let increased = increaseLoad(from: topWeight, exercise: exercise, unit: unit)
            return LoadPrescription(
                weight: increased,
                reps: lower,
                note: "Hit \(upper)+ reps on every set (\(lastText)). Load goes up."
            )
        }

        if minReps >= lower {
            let target = min(minReps + 1, upper)
            return LoadPrescription(
                weight: rounding.roundToValidWeight(topWeight, for: equipment, exerciseName: name),
                reps: target,
                note: "Last time \(lastText). Same load, aim for \(target) reps."
            )
        }

        let reduced = rounding.weightAtOrBelow(topWeight * 0.9, for: equipment, exerciseName: name)
        return LoadPrescription(
            weight: reduced < topWeight ? reduced : max(0, topWeight - minimumIncrement(exercise: exercise, unit: unit)),
            reps: lower,
            note: "Fell below \(lower) reps last time (\(lastText)). Load comes down."
        )
    }

    /// Deload loads: same as week 1 for the first half of the week, then about half.
    func deloadPrescription(
        exercise: Exercise,
        scheme: RepScheme,
        history: [ExerciseExposure],
        unit: WeightUnit,
        firstWeekLoad: Double?,
        lateInWeek: Bool
    ) -> LoadPrescription {
        let reference = firstWeekLoad
            ?? history.first(where: { !$0.isDeload })?.workingSets(in: unit).map(\.weight).max()
        guard let reference, reference > 0 else {
            return LoadPrescription(weight: nil, reps: scheme.lower, note: "Deload: keep it light and easy")
        }
        if lateInWeek {
            let half = rounding.weightAtOrBelow(reference * 0.5, for: exercise.equipment, exerciseName: exercise.name)
            return LoadPrescription(weight: half, reps: scheme.lower, note: "Deload: half load, half sets")
        }
        let weight = rounding.roundToValidWeight(reference, for: exercise.equipment, exerciseName: exercise.name)
        return LoadPrescription(weight: weight, reps: scheme.lower, note: "Deload: week 1 load, half sets, easy reps")
    }

    private func increaseLoad(from weight: Double, exercise: Exercise, unit: WeightUnit) -> Double {
        let next = rounding.nextWeightUp(from: weight, for: exercise.equipment, exerciseName: exercise.name)
        if next > weight + 0.001 { return next }
        return weight + minimumIncrement(exercise: exercise, unit: unit)
    }

    private func minimumIncrement(exercise: Exercise, unit: WeightUnit) -> Double {
        switch (unit, exercise.isCompound) {
        case (.kilograms, true): return 2.5
        case (.kilograms, false): return 1.25
        case (.pounds, true): return 5
        case (.pounds, false): return 2.5
        }
    }
}

/// Performance-based fatigue signals within a mesocycle.
///
/// An exercise is regressing when its best estimated 1RM falls more than 2% from the previous
/// exposure. A muscle whose exercises are mostly regressing holds its volume instead of adding
/// sets; widespread regression means fatigue is outpacing recovery and an early deload is due.
enum FatigueMonitor {
    static let regressionThreshold = 0.98

    static func isRegressing(_ exposures: [ExerciseExposure], unit: WeightUnit) -> Bool {
        let performances = exposures.filter { !$0.isDeload }.prefix(2).compactMap { $0.bestPerformance(in: unit) }
        guard performances.count == 2 else { return false }
        return performances[0] < performances[1] * regressionThreshold
    }

    struct Assessment: Equatable {
        var regressingMuscles: Set<MuscleGroup>
        var regressingExercises: Set<String>
        var recommendsDeload: Bool
    }

    static func assess(
        plan: TrainingPlan,
        exposuresByExercise: [String: [ExerciseExposure]],
        unit: WeightUnit
    ) -> Assessment {
        var regressingExercises = Set<String>()
        var exercisesByMuscle: [MuscleGroup: (regressing: Int, measured: Int)] = [:]

        for session in plan.sessions {
            for planned in session.exercises {
                let key = planned.exercise.lookupKey
                let exposures = (exposuresByExercise[key] ?? []).filter {
                    $0.programSession?.planID == plan.id && $0.programSession?.mesocycle == plan.mesocycle
                }
                guard exposures.filter({ !$0.isDeload }).count >= 2 else { continue }
                let regressing = isRegressing(exposures, unit: unit)
                if regressing { regressingExercises.insert(key) }
                var tally = exercisesByMuscle[planned.targetMuscle] ?? (0, 0)
                tally.measured += 1
                if regressing { tally.regressing += 1 }
                exercisesByMuscle[planned.targetMuscle] = tally
            }
        }

        let regressingMuscles = Set(exercisesByMuscle.compactMap { muscle, tally in
            tally.measured > 0 && Double(tally.regressing) / Double(tally.measured) >= 0.5 ? muscle : nil
        })
        let measuredMuscles = exercisesByMuscle.values.filter { $0.measured > 0 }.count
        let recommendsDeload = regressingMuscles.count >= 2
            && measuredMuscles > 0
            && Double(regressingMuscles.count) / Double(measuredMuscles) >= 1.0 / 3.0

        return Assessment(
            regressingMuscles: regressingMuscles,
            regressingExercises: regressingExercises,
            recommendsDeload: recommendsDeload
        )
    }
}
