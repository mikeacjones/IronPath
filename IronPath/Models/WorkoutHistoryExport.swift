import Foundation

extension WorkoutHistory {
    /// All saved workouts, oldest first, as JSON (pretty-printed, sorted keys, ISO 8601
    /// dates) or CSV.
    func export(_ format: ExportFormat) -> String {
        switch format {
        case .json: return json()
        case .csv: return csv()
        }
    }

    private func json() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(Array(workouts.reversed())),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    private func csv() -> String {
        var csv = "Workout Name,Date,Exercise,Set,Set Type,Target Reps,Actual Reps,Weight,Target Duration,Actual Duration,Weight Unit,Completed\n"

        for workout in workouts.reversed() {
            let dateStr = workout.completedAt?.ISO8601Format() ?? "N/A"
            let unit = workout.weightUnit.rawValue

            for exercise in workout.exercises {
                for set in exercise.sets {
                    let completed = set.isCompleted ? "Yes" : "No"
                    let setType = set.setType.rawValue

                    if set.setType == .timed, let config = set.timedSetConfig {
                        let targetDuration = Self.csvDuration(config.targetDuration)
                        let actualDuration = config.actualDuration.map { Self.csvDuration($0) } ?? "N/A"
                        let weight = config.addedWeight.map { Self.csvWeight($0, unit: workout.weightUnit) } ?? "N/A"

                        csv += "\"\(workout.name)\",\(dateStr),\"\(exercise.exercise.name)\",\(set.setNumber),\(setType),N/A,N/A,\(weight),\(targetDuration),\(actualDuration),\(unit),\(completed)\n"
                    } else {
                        let weight = set.weight.map { Self.csvWeight($0, unit: workout.weightUnit) } ?? "N/A"
                        let actualReps = set.actualReps.map { String($0) } ?? "N/A"

                        csv += "\"\(workout.name)\",\(dateStr),\"\(exercise.exercise.name)\",\(set.setNumber),\(setType),\(set.targetReps),\(actualReps),\(weight),N/A,N/A,\(unit),\(completed)\n"
                    }
                }
            }
        }

        return csv
    }

    private static func csvDuration(_ seconds: TimeInterval) -> String {
        String(format: "%.0f", seconds)
    }

    /// A "." separator and no grouping, whatever the device locale.
    private static func csvWeight(_ weight: Double, unit: WeightUnit) -> String {
        EquipmentLoad(profile: .defaultProfile, unit: unit).promptText(weight)
    }
}
