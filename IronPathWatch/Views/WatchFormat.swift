import Foundation

enum WatchFormat {
    static func weight(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded(.up)), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// The weight tile's text. Zero means bodyweight for bodyweight exercises and "not chosen yet" otherwise.
    static func load(_ weight: Double?, isBodyweight: Bool) -> String {
        if let weight, weight > 0 { return self.weight(weight) }
        return isBodyweight ? "BW" : "–"
    }

    /// e.g. "135 × 10", "BW × 12", "45s", "+25 lbs · 45s".
    static func entry(weight: Double?, reps: Int?, seconds: Int?, unit: String, isBodyweight: Bool) -> String {
        if let seconds {
            if let weight, weight > 0 { return "+\(self.weight(weight)) \(unit) · \(seconds)s" }
            return "\(seconds)s"
        }
        return "\(load(weight, isBodyweight: isBodyweight)) × \(reps ?? 0)"
    }

    static func target(of step: WatchStep, in exercise: WatchExercise, unit: String) -> String {
        entry(weight: step.targetWeight, reps: step.targetReps, seconds: step.targetSeconds, unit: unit, isBodyweight: exercise.isBodyweight)
    }

    static func logged(_ step: WatchStep, in exercise: WatchExercise, unit: String) -> String {
        entry(weight: step.weight, reps: step.reps, seconds: step.seconds, unit: unit, isBodyweight: exercise.isBodyweight)
    }
}
