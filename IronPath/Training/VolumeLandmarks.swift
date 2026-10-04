import Foundation

/// Weekly hard-set landmarks for a muscle, following Renaissance Periodization's volume model.
///
/// - MV: maintenance volume — enough to keep size.
/// - MEV: minimum effective volume — where growth starts; a mesocycle begins here.
/// - MAV: maximum adaptive volume — the range where most growth happens.
/// - MRV: maximum recoverable volume — more than this can't be recovered from.
struct VolumeLandmarks: Equatable {
    let mv: Int
    let mev: Int
    let mavLow: Int
    let mavHigh: Int
    let mrv: Int

    /// Population averages from RP's hypertrophy guide. Shoulders use side/rear delt values
    /// because pressing already covers front delts.
    static func forMuscle(_ muscle: MuscleGroup) -> VolumeLandmarks {
        switch muscle {
        case .chest: return VolumeLandmarks(mv: 4, mev: 6, mavLow: 12, mavHigh: 20, mrv: 22)
        case .back: return VolumeLandmarks(mv: 6, mev: 10, mavLow: 14, mavHigh: 22, mrv: 25)
        case .shoulders: return VolumeLandmarks(mv: 0, mev: 8, mavLow: 16, mavHigh: 22, mrv: 26)
        case .biceps: return VolumeLandmarks(mv: 4, mev: 8, mavLow: 14, mavHigh: 20, mrv: 26)
        case .triceps: return VolumeLandmarks(mv: 4, mev: 6, mavLow: 10, mavHigh: 14, mrv: 18)
        case .quads: return VolumeLandmarks(mv: 6, mev: 8, mavLow: 12, mavHigh: 18, mrv: 20)
        case .hamstrings: return VolumeLandmarks(mv: 3, mev: 4, mavLow: 10, mavHigh: 16, mrv: 20)
        case .glutes: return VolumeLandmarks(mv: 0, mev: 0, mavLow: 4, mavHigh: 12, mrv: 16)
        case .calves: return VolumeLandmarks(mv: 6, mev: 8, mavLow: 12, mavHigh: 16, mrv: 20)
        case .abs: return VolumeLandmarks(mv: 0, mev: 0, mavLow: 16, mavHigh: 20, mrv: 25)
        case .traps: return VolumeLandmarks(mv: 0, mev: 0, mavLow: 12, mavHigh: 20, mrv: 26)
        case .forearms: return VolumeLandmarks(mv: 0, mev: 2, mavLow: 6, mavHigh: 10, mrv: 14)
        case .obliques: return VolumeLandmarks(mv: 0, mev: 0, mavLow: 4, mavHigh: 8, mrv: 12)
        case .lowerBack: return VolumeLandmarks(mv: 0, mev: 0, mavLow: 2, mavHigh: 6, mrv: 10)
        }
    }

    /// Direct weekly sets at the start of a mesocycle. Muscles with an MEV of zero still get a
    /// little direct work so they progress rather than relying only on indirect volume.
    func startingSets(for level: FitnessLevel) -> Int {
        let base = max(mev, 2)
        switch level {
        case .beginner: return max(2, base - 2)
        case .intermediate: return base
        case .advanced: return base + 2
        }
    }

    /// Direct weekly sets in the last accumulation week. Never exceeds MRV.
    func peakSets(for level: FitnessLevel) -> Int {
        let target: Int
        switch level {
        case .beginner: target = mavLow
        case .intermediate: target = (mavLow + mavHigh + 1) / 2
        case .advanced: target = mavHigh
        }
        return min(max(target, startingSets(for: level)), mrv)
    }
}

extension MuscleGroup {
    /// Muscles the planner programs directly. Others are trained indirectly by compounds.
    static let programmable: [MuscleGroup] = [
        .chest, .back, .shoulders, .quads, .hamstrings, .glutes, .biceps, .triceps, .calves, .abs
    ]

    /// Larger muscles are trained first in a session.
    var sessionPriority: Int {
        switch self {
        case .quads: return 0
        case .chest: return 1
        case .back: return 2
        case .hamstrings: return 3
        case .glutes: return 4
        case .shoulders: return 5
        case .triceps: return 6
        case .biceps: return 7
        case .calves: return 8
        case .traps: return 9
        case .forearms: return 10
        case .abs: return 11
        case .obliques: return 12
        case .lowerBack: return 13
        }
    }
}

/// Counts weekly sets per muscle: one per set where the muscle is a primary target, half
/// per set where it's secondary.
enum VolumeCounter {
    static func weeklySets(in workouts: [Workout]) -> [MuscleGroup: Double] {
        var totals: [MuscleGroup: Double] = [:]
        for workout in workouts {
            for exercise in workout.exercises {
                let hardSets = Double(exercise.sets.filter { $0.isCompleted && $0.setType != .warmup }.count)
                guard hardSets > 0 else { continue }
                for muscle in exercise.exercise.primaryMuscleGroups {
                    totals[muscle, default: 0] += hardSets
                }
                for muscle in exercise.exercise.secondaryMuscleGroups where !exercise.exercise.primaryMuscleGroups.contains(muscle) {
                    totals[muscle, default: 0] += hardSets * 0.5
                }
            }
        }
        return totals
    }
}
