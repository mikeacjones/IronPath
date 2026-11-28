import Foundation

// MARK: - Import Result

/// Result of importing workouts
struct ImportResult {
    /// Workouts converted and now in Workout History.
    var successCount: Int
    var failedWorkouts: [(ParsedWorkout, Error)]
    /// Workouts that history's cap pushed out: converted ones that did not fit, and
    /// previously saved ones the import displaced. The oldest by date go first.
    var droppedCount: Int = 0

    var hasFailures: Bool {
        !failedWorkouts.isEmpty
    }

    var totalCount: Int {
        successCount + failedWorkouts.count
    }
}

// MARK: - Import Manager Protocol

protocol ImportManaging {
    /// Import parsed workouts into the data store
    func importWorkouts(_ session: ImportSession) async throws -> ImportResult
}

// MARK: - Import Manager

/// Manages the import process from ParsedWorkout to persisted Workout
@MainActor
final class ImportManager: ImportManaging {
    // MARK: - Dependencies

    private let history: WorkoutHistory
    private let exerciseMatcher: ExerciseMatching

    // MARK: - Errors

    enum ImportError: LocalizedError {
        case unmappedExercise(String)
        case invalidData(String)
        case persistenceFailed(Error)

        var errorDescription: String? {
            switch self {
            case .unmappedExercise(let name):
                return "Exercise '\(name)' has not been mapped to a database exercise"
            case .invalidData(let details):
                return "Invalid workout data: \(details)"
            case .persistenceFailed(let error):
                return "Failed to save workout: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Initialization

    init(
        history: WorkoutHistory,
        exerciseMatcher: ExerciseMatching? = nil
    ) {
        self.history = history
        self.exerciseMatcher = exerciseMatcher ?? ExerciseMatcher()
    }

    // MARK: - Public Methods

    func importWorkouts(_ session: ImportSession) async throws -> ImportResult {
        var converted: [Workout] = []
        var failedWorkouts: [(ParsedWorkout, Error)] = []

        // Import each selected workout
        for parsedWorkout in session.workoutsToImport {
            do {
                let workout = try convertToWorkout(parsedWorkout, session: session)
                converted.append(workout)
            } catch {
                failedWorkouts.append((parsedWorkout, error))
            }
        }

        // One storage write for the whole import.
        let countBefore = history.workouts.count
        history.save(contentsOf: converted)
        let keptIDs = Set(history.workouts.map(\.id))
        let saved = converted.filter { keptIDs.contains($0.id) }.count
        let dropped = countBefore + converted.count - history.workouts.count

        return ImportResult(successCount: saved, failedWorkouts: failedWorkouts, droppedCount: dropped)
    }

    // MARK: - Private Methods

    private func convertToWorkout(_ parsed: ParsedWorkout, session: ImportSession) throws -> Workout {
        var workoutExercises: [WorkoutExercise] = []

        // Convert each parsed exercise
        for (exerciseIndex, parsedExercise) in parsed.exercises.enumerated() {
            // Get the mapped exercise
            guard let exercise = parsedExercise.matchedExercise ?? session.exerciseMappings[parsedExercise.name] else {
                throw ImportError.unmappedExercise(parsedExercise.name)
            }

            var importedExercise = exercise
            if let importedMultiplier = parsedExercise.sets.first?.multiplier, importedMultiplier > 0 {
                importedExercise.multiplier = importedMultiplier
            }

            // Convert sets
            let sets = parsedExercise.sets.enumerated().map { setIndex, parsedSet in
                ExerciseSet(
                    setNumber: setIndex + 1,
                    setType: parsedSet.isWarmup ? .warmup : .standard,
                    targetReps: parsedSet.reps,
                    actualReps: parsedSet.reps,
                    weight: parsedSet.weight,
                    restPeriod: 60,  // Default 60 seconds rest
                    completedAt: parsed.date
                )
            }

            guard !sets.isEmpty else {
                throw ImportError.invalidData("Exercise '\(parsedExercise.name)' has no sets")
            }

            let workoutExercise = WorkoutExercise(
                exercise: importedExercise,
                sets: sets,
                orderIndex: exerciseIndex,
                notes: parsedExercise.sets.compactMap { $0.note.isEmpty ? nil : $0.note }.joined(separator: "; "),
                isTimedMode: false
            )

            workoutExercises.append(workoutExercise)
        }

        guard !workoutExercises.isEmpty else {
            throw ImportError.invalidData("Workout has no exercises")
        }

        // Create the workout
        let workout = Workout(
            name: parsed.name,
            exercises: workoutExercises,
            createdAt: parsed.date,
            startedAt: parsed.date,
            completedAt: parsed.date,
            notes: "Imported from FitBod",
            weightUnit: session.sourceUnit
        )

        return workout
    }
}
