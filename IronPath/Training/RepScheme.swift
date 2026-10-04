import Foundation

/// Rep range and rest for an exercise, based on training style and exercise type.
///
/// Hypertrophy works across roughly 5–30 reps when sets are taken close to failure; heavier
/// compounds sit lower in that range, isolation and small muscles higher.
struct RepScheme: Codable, Hashable {
    var lower: Int
    var upper: Int
    var restSeconds: Int

    var range: ClosedRange<Int> { lower...upper }

    static func make(
        for exercise: Exercise,
        style: TrainingStyle,
        isFirstCompoundOfSession: Bool,
        preferredRest: Int
    ) -> RepScheme {
        let compound = exercise.isCompound
        let heavyEquipment = [.barbell, .squat, .trapBar].contains(exercise.equipment)
        let smallMuscle = !exercise.primaryMuscleGroups.isDisjoint(with: [.calves, .abs, .obliques, .forearms])
            || exercise.lookupKey.contains("lateral") || exercise.lookupKey.contains("rear delt") || exercise.lookupKey.contains("face pull")

        let reps: (Int, Int)
        switch style {
        case .hypertrophy:
            if compound && heavyEquipment { reps = (6, 10) }
            else if compound { reps = (8, 12) }
            else if smallMuscle { reps = (12, 20) }
            else { reps = (10, 15) }
        case .strength:
            if compound && heavyEquipment { reps = (3, 6) }
            else if compound { reps = (5, 8) }
            else if smallMuscle { reps = (10, 15) }
            else { reps = (8, 12) }
        case .powerbuilding:
            if compound && isFirstCompoundOfSession { reps = (4, 6) }
            else if compound { reps = (6, 10) }
            else if smallMuscle { reps = (12, 20) }
            else { reps = (10, 15) }
        case .endurance:
            if compound { reps = (12, 15) }
            else { reps = (15, 20) }
        }

        let rest: Int
        if compound {
            let base = style == .strength || (style == .powerbuilding && isFirstCompoundOfSession) ? 180 : 150
            rest = style == .endurance ? max(60, min(preferredRest, 90)) : max(base, preferredRest)
        } else {
            rest = style == .endurance ? 60 : max(60, min(preferredRest, 120))
        }

        return RepScheme(lower: reps.0, upper: reps.1, restSeconds: rest)
    }
}

/// Reps-in-reserve targets across a mesocycle: effort rises each week (RIR 3 → 0), then a deload.
enum EffortSchedule {
    static func targetRIR(week: Int, accumulationWeeks: Int, experience: FitnessLevel) -> Int {
        let floor = experience == .beginner ? 1 : 0
        guard accumulationWeeks > 1 else { return max(floor, 2) }
        let progress = Double(min(week, accumulationWeeks - 1)) / Double(accumulationWeeks - 1)
        let rir = Int((3.0 - 3.0 * progress).rounded())
        return max(floor, rir)
    }

    static func describe(rir: Int) -> String {
        switch rir {
        case 0: return "Stop at failure (0 reps in reserve)"
        case 1: return "Stop 1 rep short of failure"
        default: return "Stop \(rir) reps short of failure"
        }
    }
}
