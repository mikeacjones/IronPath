import Foundation

/// Builds a mesocycle: weekly sets per muscle start near MEV and rise toward MAV (never past
/// MRV), spread over the split's sessions and trimmed to fit the session length.
struct MesocyclePlanner {
    /// Upper bound on direct sets for one muscle in one session; more is mostly junk volume.
    static let maxSetsPerMusclePerSession = 10
    static let maxSetsPerExercise = 5
    /// Average time per working set including rest, used to fit sessions to their length.
    static let secondsPerSet = 160.0
    static let warmupMinutes = 5.0

    let selector: ExerciseSelector

    func makePlan(configuration: PlanConfiguration, mesocycle: Int) -> TrainingPlan {
        let foci = SplitTemplates.sessions(for: configuration.split, daysPerWeek: configuration.daysPerWeek)
        let weeks = configuration.accumulationWeeks
        let budget = Self.setBudget(minutes: configuration.sessionMinutes)

        // Weekly direct sets per muscle, per accumulation week.
        var weeklyTargets: [MuscleGroup: [Int]] = [:]
        for muscle in MuscleGroup.programmable {
            let frequency = foci.filter { $0.muscles.contains(muscle) }.count
            guard frequency > 0 else { continue }
            let landmarks = VolumeLandmarks.forMuscle(muscle)
            let start = landmarks.startingSets(for: configuration.experience)
            let peak = landmarks.peakSets(for: configuration.experience)
            weeklyTargets[muscle] = (0..<weeks).map { week in
                let progress = weeks > 1 ? Double(week) / Double(weeks - 1) : 1
                return Int((Double(start) + Double(peak - start) * progress).rounded())
            }
        }

        // Per-session sets per muscle, per week: [day][muscle][week].
        var sessionSets: [[MuscleGroup: [Int]]] = Array(repeating: [:], count: foci.count)
        for (muscle, targets) in weeklyTargets {
            let days = foci.indices.filter { foci[$0].muscles.contains(muscle) }
            for week in 0..<weeks {
                let shares = Self.distribute(targets[week], across: days.count)
                for (offset, day) in days.enumerated() {
                    let sets = min(max(shares[offset], 2), Self.maxSetsPerMusclePerSession)
                    sessionSets[day][muscle, default: Array(repeating: 0, count: weeks)][week] = sets
                }
            }
        }

        // Fit each session-week to the time budget, keeping sets non-decreasing week to week.
        for day in foci.indices {
            let frequency = sessionSets[day].keys.reduce(into: [MuscleGroup: Int]()) { result, muscle in
                result[muscle] = foci.filter { $0.muscles.contains(muscle) }.count
            }
            for week in 0..<weeks {
                var sets = sessionSets[day].mapValues { $0[week] }
                let floors = sets.keys.reduce(into: [MuscleGroup: Int]()) { result, muscle in
                    if week > 0 {
                        result[muscle] = sessionSets[day][muscle]![week - 1]
                    } else {
                        let mev = VolumeLandmarks.forMuscle(muscle).startingSets(for: configuration.experience)
                        result[muscle] = max(2, Int((Double(mev) / Double(frequency[muscle] ?? 1)).rounded(.up)))
                    }
                }
                Self.fit(&sets, budget: budget, floors: floors)
                for (muscle, value) in sets { sessionSets[day][muscle]![week] = value }
            }
        }

        // Actual weekly targets after trimming, for display against landmarks.
        var effectiveTargets: [MuscleGroup: [Int]] = [:]
        for day in foci.indices {
            for (muscle, sets) in sessionSets[day] {
                var running = effectiveTargets[muscle] ?? Array(repeating: 0, count: weeks)
                for week in 0..<weeks { running[week] += sets[week] }
                effectiveTargets[muscle] = running
            }
        }

        var usedByMuscle: [MuscleGroup: Set<String>] = [:]
        var sessions: [PlannedSession] = []
        for (day, focus) in foci.enumerated() {
            let sessionMuscles = Set(focus.muscles)
            var usedInSession = Set<String>()
            var planned: [PlannedExercise] = []

            for muscle in focus.muscles {
                guard let setsByWeek = sessionSets[day][muscle] else { continue }
                let peak = setsByWeek.max() ?? 0
                let start = setsByWeek.first ?? 0
                let exerciseCount = min(3, max(1, min((peak + Self.maxSetsPerExercise - 1) / Self.maxSetsPerExercise, start)))
                let picks = selector.select(
                    count: exerciseCount,
                    for: muscle,
                    sessionMuscles: sessionMuscles,
                    excluding: usedInSession,
                    avoidIfPossible: usedByMuscle[muscle] ?? [],
                    seed: mesocycle &* 1000 &+ day
                )
                guard !picks.isEmpty else { continue }

                let ordered = picks.sorted { ($0.isCompound ? 0 : 1) < ($1.isCompound ? 0 : 1) }
                let perExercise: [[Int]] = ordered.indices.map { index in
                    setsByWeek.map { total in
                        let shares = Self.distribute(total, across: ordered.count)
                        return min(max(shares[index], 1), Self.maxSetsPerExercise)
                    }
                }
                for (index, exercise) in ordered.enumerated() {
                    usedInSession.insert(exercise.lookupKey)
                    usedByMuscle[muscle, default: []].insert(exercise.lookupKey)
                    planned.append(PlannedExercise(
                        exercise: exercise,
                        targetMuscle: muscle,
                        repScheme: RepScheme(lower: 8, upper: 12, restSeconds: 90),
                        setsByWeek: perExercise[index]
                    ))
                }
            }

            planned.sort { lhs, rhs in
                if lhs.exercise.isCompound != rhs.exercise.isCompound { return lhs.exercise.isCompound }
                return lhs.targetMuscle.sessionPriority < rhs.targetMuscle.sessionPriority
            }
            var firstCompoundAssigned = false
            for index in planned.indices {
                let isFirstCompound = planned[index].exercise.isCompound && !firstCompoundAssigned
                if isFirstCompound { firstCompoundAssigned = true }
                planned[index].repScheme = RepScheme.make(
                    for: planned[index].exercise,
                    style: configuration.trainingStyle,
                    isFirstCompoundOfSession: isFirstCompound,
                    preferredRest: configuration.preferredRest
                )
            }

            sessions.append(PlannedSession(day: day, focus: focus, exercises: planned))
        }

        return TrainingPlan(
            mesocycle: mesocycle,
            configuration: configuration,
            sessions: sessions,
            weeklyTargets: effectiveTargets
        )
    }

    static func setBudget(minutes: Int) -> Int {
        max(8, Int((Double(minutes) - warmupMinutes) * 60 / secondsPerSet))
    }

    /// Trims a session to `budget` sets. Volume above each muscle's floor goes first (largest
    /// excess first); if that isn't enough, smaller muscles give up sets before larger ones so
    /// the big lifts keep their productive volume. No muscle drops below two sets.
    static func fit(_ sets: inout [MuscleGroup: Int], budget: Int, floors: [MuscleGroup: Int]) {
        var total = sets.values.reduce(0, +)
        let byLowestPriority = sets.keys.sorted { $0.sessionPriority > $1.sessionPriority }

        while total > budget {
            let excess = byLowestPriority
                .map { ($0, sets[$0]! - min(floors[$0] ?? 2, sets[$0]!)) }
                .filter { $0.1 > 0 }
                .max { $0.1 < $1.1 }
            guard let (muscle, _) = excess else { break }
            sets[muscle]! -= 1
            total -= 1
        }

        while total > budget {
            guard let muscle = byLowestPriority.first(where: { sets[$0]! > 2 }) else { break }
            sets[muscle]! -= 1
            total -= 1
        }
    }

    /// Splits `total` into `parts` near-equal integers, larger shares first.
    static func distribute(_ total: Int, across parts: Int) -> [Int] {
        guard parts > 0 else { return [] }
        let base = total / parts
        let remainder = total % parts
        return (0..<parts).map { base + ($0 < remainder ? 1 : 0) }
    }
}
