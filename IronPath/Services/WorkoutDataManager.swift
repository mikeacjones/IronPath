import Foundation

/// Workout history storage. Each workout is its own synced record; reads come from an
/// in-memory cache sorted chronologically (oldest first) by completion date.
@Observable
@MainActor
final class WorkoutDataManager {
    static let shared = WorkoutDataManager(store: .shared)

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private var remoteChangeObserver: NSObjectProtocol?

    /// All saved workouts, oldest first.
    private(set) var history: [Workout] = []

    init(store: DocumentStore) {
        self.store = store
        reload()
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .documentStoreDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func reload() {
        history = store.values(.workout, as: Workout.self).sorted(by: Workout.chronologicalOrder)
    }

    // MARK: - CRUD

    /// Save a completed workout. Saving an ID that already exists is a no-op.
    func saveWorkout(_ workout: Workout) {
        guard !history.contains(where: { $0.id == workout.id }) else { return }
        store.upsert(workout, kind: .workout, id: workout.id, sortDate: workout.historyDate)
        insertSorted(workout)
    }

    /// Save many workouts at once (imports). Returns the number actually inserted.
    @discardableResult
    func saveWorkouts(_ workouts: [Workout]) -> Int {
        let existing = Set(history.map(\.id))
        let new = workouts.filter { !existing.contains($0.id) }
        let inserted = store.insertMissing(new.map { ($0, $0.id, $0.historyDate) }, kind: .workout)
        if inserted > 0 { reload() }
        return inserted
    }

    func getWorkoutHistory() -> [Workout] {
        history
    }

    func getWorkout(byId id: UUID) -> Workout? {
        history.first { $0.id == id }
    }

    func updateWorkout(_ workout: Workout) {
        guard let index = history.firstIndex(where: { $0.id == workout.id }) else { return }
        store.upsert(workout, kind: .workout, id: workout.id, sortDate: workout.historyDate)
        history.remove(at: index)
        insertSorted(workout)
    }

    func deleteWorkout(byId id: UUID) {
        store.delete(.workout, id: id)
        history.removeAll { $0.id == id }
    }

    func deleteWorkouts(byIds ids: Set<UUID>) {
        for id in ids {
            store.delete(.workout, id: id)
        }
        history.removeAll { ids.contains($0.id) }
    }

    func clearHistory() {
        store.deleteAll(.workout)
        history = []
    }

    private func insertSorted(_ workout: Workout) {
        let index = history.firstIndex { Workout.chronologicalOrder(workout, $0) } ?? history.endIndex
        history.insert(workout, at: index)
    }

    // MARK: - Queries

    /// Most recent logged instance of an exercise (matched case-insensitively by name).
    func getLastWorkoutWith(exerciseName: String, excludeDeload: Bool = true) -> WorkoutExercise? {
        lastEntry(for: exerciseName, excludeDeload: excludeDeload)?.exercise
    }

    /// Most recent logged instance of an exercise along with the unit it was logged in.
    func lastEntry(for exerciseName: String, excludeDeload: Bool = true) -> (exercise: WorkoutExercise, unit: WeightUnit, date: Date)? {
        let key = Exercise.lookupKey(for: exerciseName)
        for workout in history.reversed() {
            if excludeDeload && workout.isDeload { continue }
            if let exercise = workout.exercises.first(where: { $0.exercise.lookupKey == key }) {
                return (exercise, workout.weightUnit, workout.historyDate)
            }
        }
        return nil
    }

    /// Recent logged instances of an exercise, newest first.
    func recentEntries(for exerciseName: String, limit: Int, excludeDeload: Bool = false) -> [(exercise: WorkoutExercise, unit: WeightUnit, date: Date)] {
        let key = Exercise.lookupKey(for: exerciseName)
        var results: [(WorkoutExercise, WeightUnit, Date)] = []
        for workout in history.reversed() {
            if excludeDeload && workout.isDeload { continue }
            if let exercise = workout.exercises.first(where: { $0.exercise.lookupKey == key }) {
                results.append((exercise, workout.weightUnit, workout.historyDate))
                if results.count >= limit { break }
            }
        }
        return results
    }

    func getWorkoutStats() -> WorkoutStats {
        let completed = history.filter { $0.isCompleted }
        let displayUnit = GymSettings.shared.preferredWeightUnit

        let totalVolume = completed.reduce(0.0) { total, workout in
            total + WeightUnit.convert(workout.totalVolume, from: workout.weightUnit, to: displayUnit)
        }

        let calendar = Calendar.current
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start
            ?? Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let thisWeek = completed.filter { ($0.completedAt ?? .distantPast) >= weekStart }

        let durations = completed.compactMap(\.duration).filter { $0 > 0 }
        let averageDuration = durations.isEmpty ? 0 : durations.reduce(0, +) / Double(durations.count)

        return WorkoutStats(
            totalWorkouts: completed.count,
            totalVolume: totalVolume,
            workoutsThisWeek: thisWeek.count,
            averageWorkoutDuration: averageDuration,
            weightUnit: displayUnit
        )
    }

    // MARK: - Export

    func exportHistoryAsJSON() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(history)
    }

    func exportHistoryAsCSV() -> String {
        var csv = "Workout Name,Date,Exercise,Set,Set Type,Target Reps,Actual Reps,Weight,Target Duration,Actual Duration,Weight Unit,Completed\n"

        for workout in history {
            let dateStr = workout.completedAt?.ISO8601Format() ?? "N/A"
            let unit = workout.weightUnit.rawValue

            for exercise in workout.exercises {
                for set in exercise.sets {
                    let completed = set.isCompleted ? "Yes" : "No"
                    var fields = [
                        Self.csvField(workout.name),
                        dateStr,
                        Self.csvField(exercise.exercise.name),
                        String(set.setNumber),
                        Self.csvField(set.setType.rawValue)
                    ]

                    if set.setType == .timed, let config = set.timedSetConfig {
                        fields += [
                            "N/A",
                            "N/A",
                            config.addedWeight.map { WeightConverter.format($0, unit: workout.weightUnit, includeUnit: false) } ?? "N/A",
                            String(format: "%.0f", config.targetDuration),
                            config.actualDuration.map { String(format: "%.0f", $0) } ?? "N/A"
                        ]
                    } else {
                        fields += [
                            String(set.targetReps),
                            set.actualReps.map(String.init) ?? "N/A",
                            set.weight.map { WeightConverter.format($0, unit: workout.weightUnit, includeUnit: false) } ?? "N/A",
                            "N/A",
                            "N/A"
                        ]
                    }
                    fields += [unit, completed]
                    csv += fields.joined(separator: ",") + "\n"
                }
            }
        }

        return csv
    }

    /// Quotes a CSV field and escapes embedded quotes per RFC 4180.
    static func csvField(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

struct WorkoutStats {
    let totalWorkouts: Int
    let totalVolume: Double
    let workoutsThisWeek: Int
    let averageWorkoutDuration: TimeInterval
    let weightUnit: WeightUnit
}

extension Workout {
    /// Date a workout belongs to in history.
    var historyDate: Date {
        completedAt ?? startedAt ?? createdAt
    }

    static func chronologicalOrder(_ lhs: Workout, _ rhs: Workout) -> Bool {
        if lhs.historyDate != rhs.historyDate {
            return lhs.historyDate < rhs.historyDate
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

// MARK: - Workout Personal Records

/// Represents a personal record achieved in a workout
struct WorkoutPR: Identifiable {
    let id = UUID()
    let exerciseName: String
    let type: PRType
    let newValue: Double
    let previousValue: Double?

    enum PRType {
        case weight      // Heaviest weight lifted
        case volume      // Highest total volume for exercise
        case reps        // Most reps at a given weight

        var displayName: String {
            switch self {
            case .weight: return "Weight PR"
            case .volume: return "Volume PR"
            case .reps: return "Rep PR"
            }
        }

        var icon: String {
            switch self {
            case .weight: return "scalemass.fill"
            case .volume: return "chart.bar.fill"
            case .reps: return "repeat"
            }
        }
    }
}

extension WorkoutDataManager {
    /// Detect personal records achieved in a workout, compared against earlier non-deload workouts.
    func detectWorkoutPRs(in workout: Workout) -> [WorkoutPR] {
        guard !workout.isDeload else { return [] }

        let earlier = history.filter {
            !$0.isDeload && $0.id != workout.id && $0.historyDate < workout.historyDate
        }
        let currentUnit = workout.weightUnit
        var prs: [WorkoutPR] = []

        for workoutExercise in workout.exercises {
            let key = workoutExercise.exercise.lookupKey
            let completedSets = workoutExercise.sets.filter { $0.isCompleted && $0.setType != .warmup }
            guard !completedSets.isEmpty else { continue }

            let previous = earlier.flatMap { historical in
                historical.exercises
                    .filter { $0.exercise.lookupKey == key }
                    .map { (exercise: $0, unit: historical.weightUnit) }
            }

            if let maxWeight = completedSets.compactMap(\.weight).max(), maxWeight > 0 {
                let previousMax = previous.flatMap { entry in
                    entry.exercise.sets
                        .filter { $0.isCompleted && $0.setType != .warmup }
                        .compactMap { $0.weight.map { WeightUnit.convert($0, from: entry.unit, to: currentUnit) } }
                }.max()

                if let previousMax {
                    if maxWeight > previousMax + 0.01 {
                        prs.append(WorkoutPR(exerciseName: workoutExercise.exercise.name, type: .weight, newValue: maxWeight, previousValue: previousMax))
                    } else {
                        let reps = completedSets.filter { ($0.weight ?? 0) >= maxWeight - 0.01 }.compactMap(\.actualReps).max() ?? 0
                        let previousReps = previous.flatMap { entry in
                            entry.exercise.sets
                                .filter { set in
                                    guard set.isCompleted, set.setType != .warmup, let weight = set.weight else { return false }
                                    return WeightUnit.convert(weight, from: entry.unit, to: currentUnit) >= maxWeight - 0.01
                                }
                                .compactMap(\.actualReps)
                        }.max()
                        if let previousReps, reps > previousReps {
                            prs.append(WorkoutPR(exerciseName: workoutExercise.exercise.name, type: .reps, newValue: Double(reps), previousValue: Double(previousReps)))
                        }
                    }
                } else {
                    prs.append(WorkoutPR(exerciseName: workoutExercise.exercise.name, type: .weight, newValue: maxWeight, previousValue: nil))
                }
            }

            let volume = workoutExercise.totalVolume
            if volume > 0 {
                let previousMaxVolume = previous.map {
                    WeightUnit.convert($0.exercise.totalVolume, from: $0.unit, to: currentUnit)
                }.max()
                if let previousMaxVolume, volume > previousMaxVolume + 0.01 {
                    prs.append(WorkoutPR(exerciseName: workoutExercise.exercise.name, type: .volume, newValue: volume, previousValue: previousMaxVolume))
                }
            }
        }

        return prs
    }
}
