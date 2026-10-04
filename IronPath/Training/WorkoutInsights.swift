import Foundation

/// Calorie estimates and plain-language summaries for completed workouts.
enum WorkoutInsights {
    static let defaultBodyweightKg = 75.0

    /// MET-based estimate (Compendium of Physical Activities): resistance training is about
    /// 3.5 MET at moderate effort and 6.0 when vigorous. Effort is inferred from set density.
    static func estimatedCalories(for workout: Workout, bodyweightKg: Double?) -> Int {
        let workingSets = workout.exercises.flatMap(\.sets).filter { $0.isCompleted && $0.setType != .warmup }.count
        let minutes: Double
        if let duration = workout.duration, duration > 60 {
            minutes = duration / 60
        } else {
            minutes = Double(max(workingSets, 1)) * 2.5
        }
        let setsPerMinute = Double(workingSets) / max(minutes, 1)
        let met: Double
        if workout.isDeload {
            met = 3.5
        } else if setsPerMinute >= 0.45 {
            met = 6.0
        } else if setsPerMinute >= 0.3 {
            met = 5.0
        } else {
            met = 3.5
        }
        let kilograms = bodyweightKg ?? defaultBodyweightKg
        return max(20, Int((met * kilograms * minutes / 60).rounded()))
    }

    /// A short, factual recap: work done, PRs, and what to aim for next time.
    static func summary(for workout: Workout, prs: [WorkoutPR], previous: Workout?) -> String {
        let completedExercises = workout.exercises.filter { $0.sets.contains { $0.isCompleted } }
        let workingSets = workout.exercises.flatMap(\.sets).filter { $0.isCompleted && $0.setType != .warmup }
        let volume = WeightConverter.format(workout.totalVolume, unit: workout.weightUnit, includeUnit: true)

        var sentences: [String] = []
        sentences.append("You finished \(workingSets.count) working sets across \(completedExercises.count) exercises for \(volume) total volume.")

        if workout.isDeload {
            sentences.append("Deload sessions are meant to feel easy. Recovery now sets up the next block.")
        }

        if !prs.isEmpty {
            let names = Array(Set(prs.map(\.exerciseName))).sorted()
            let list = names.count <= 2 ? names.joined(separator: " and ") : names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) more"
            sentences.append("New personal records on \(list).")
        }

        if let previous, previous.totalVolume > 0, !workout.isDeload {
            let current = workout.totalVolume
            let prior = WeightUnit.convert(previous.totalVolume, from: previous.weightUnit, to: workout.weightUnit)
            let change = (current - prior) / prior
            if change > 0.03 {
                sentences.append("That's \(Int((change * 100).rounded()))% more volume than your last \(previous.name) session.")
            } else if change < -0.1 {
                sentences.append("Volume was \(Int((-change * 100).rounded()))% lower than your last \(previous.name) session. Check sleep and food if this continues.")
            }
        }

        let missed = workout.exercises.filter { exercise in
            guard let prescription = exercise.prescription else { return false }
            let reps = exercise.sets.filter { $0.isCompleted && $0.setType == .standard }.compactMap(\.actualReps)
            return !reps.isEmpty && reps.min()! < prescription.repRangeLower
        }
        if let first = missed.first {
            sentences.append("\(first.exercise.name) fell below its rep range; next time the load will drop slightly so you stay in range.")
        } else if workout.exercises.contains(where: { $0.prescription != nil }) && !workout.isDeload {
            sentences.append("Every exercise stayed in its rep range. Loads and reps will move up next session where you earned it.")
        }

        return sentences.joined(separator: " ")
    }
}
