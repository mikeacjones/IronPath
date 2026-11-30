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
    static func summary(for workout: Workout, prs: [WorkoutPR], previous: Workout?, unlogged: UnloggedWork? = nil) -> String {
        let unlogged = unlogged ?? workout.unloggedWork
        let completedExercises = workout.exercises.filter(\.hasCompletedWorkingSet)
        let workingSets = workout.exercises.flatMap(\.sets).filter { $0.isCompleted && $0.setType != .warmup }
        let volume = WeightConverter.format(workout.totalVolume, unit: workout.weightUnit, includeUnit: true)

        let skippedExercises = unlogged.exercises
        let endedEarly = unlogged.sets > 0

        var sentences: [String] = []
        let work = "You finished \(plural(workingSets.count, "working set")) across \(plural(completedExercises.count, "exercise"))"
        sentences.append(workout.totalVolume > 0 ? "\(work) for \(volume) total volume." : "\(work).")
        if skippedExercises > 0 {
            let verb = skippedExercises == 1 ? "wasn't logged and keeps its" : "weren't logged and keep their"
            sentences.append("\(plural(skippedExercises, "exercise")) \(verb) current targets.")
        }

        if workout.isDeload {
            sentences.append("Deload sessions are meant to feel easy. Recovery now sets up the next block.")
        }

        if !prs.isEmpty {
            let names = Array(Set(prs.map(\.exerciseName))).sorted()
            let list = names.count <= 2 ? names.joined(separator: " and ") : names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) more"
            sentences.append("New personal records on \(list).")
        }

        if let previous, previous.totalVolume > 0, !workout.isDeload, !endedEarly {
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
        } else if completedExercises.contains(where: { $0.prescription != nil }) && !workout.isDeload {
            let subject = endedEarly ? "Everything you logged" : "Every exercise"
            sentences.append("\(subject) stayed in its rep range. Loads and reps will move up next session where you earned it.")
        }

        return sentences.joined(separator: " ")
    }

    private static func plural(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }
}

extension WorkoutExercise {
    var hasCompletedWorkingSet: Bool {
        sets.contains { $0.isCompleted && $0.setType != .warmup }
    }
}

/// Planned work left undone when a session is finished early.
struct UnloggedWork: Equatable {
    var exercises = 0
    var sets = 0

    static let none = UnloggedWork()
}

extension Workout {
    var unloggedWork: UnloggedWork {
        UnloggedWork(
            exercises: exercises.filter { !$0.hasCompletedWorkingSet }.count,
            sets: exercises.flatMap(\.sets).filter { $0.setType != .warmup && !$0.isCompleted }.count
        )
    }

    /// Only what was actually done: exercises with a logged working set, and their completed sets.
    func trimmedToLoggedWork() -> Workout {
        var trimmed = self
        trimmed.exercises = exercises
            .filter(\.hasCompletedWorkingSet)
            .map { exercise in
                var exercise = exercise
                exercise.sets = exercise.sets.filter(\.isCompleted)
                return exercise
            }
        let keptIds = Set(trimmed.exercises.map(\.id))
        trimmed.exerciseGroups = exerciseGroups?
            .map { group in
                var group = group
                group.exerciseIds = group.exerciseIds.filter(keptIds.contains)
                return group
            }
            .filter { $0.exerciseIds.count >= 2 }
        return trimmed
    }
}
