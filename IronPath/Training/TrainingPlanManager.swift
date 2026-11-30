import Foundation

/// Owns the active mesocycle and turns it into workouts.
///
/// Progress is derived from logged workouts tagged with a `ProgramSessionRef`, so it stays
/// correct across devices without separately syncing a "current day" pointer.
@Observable
@MainActor
final class TrainingPlanManager {
    static let shared = TrainingPlanManager(store: .shared, workouts: .shared)

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private let workouts: WorkoutDataManager
    @ObservationIgnored private var remoteChangeObserver: NSObjectProtocol?

    private(set) var plan: TrainingPlan?

    init(store: DocumentStore, workouts: WorkoutDataManager) {
        self.store = store
        self.workouts = workouts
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
        plan = store.values(.trainingPlan, as: TrainingPlan.self).max { $0.createdAt < $1.createdAt }
    }

    // MARK: - Plan lifecycle

    @discardableResult
    func createPlan(configuration: PlanConfiguration, profile: UserProfile?) -> TrainingPlan {
        let mesocycle = (plan?.mesocycle).map { $0 + 1 } ?? 0
        let selector = ExerciseSelector.standard(environment: .current(profile: profile))
        let newPlan = MesocyclePlanner(selector: selector).makePlan(configuration: configuration, mesocycle: mesocycle)
        store.deleteAll(.trainingPlan)
        store.upsert(newPlan, kind: .trainingPlan, id: newPlan.id, sortDate: newPlan.createdAt)
        plan = newPlan
        return newPlan
    }

    /// Starts the next mesocycle with the same settings; exercises rotate.
    @discardableResult
    func startNextMesocycle(profile: UserProfile?) -> TrainingPlan? {
        guard let current = plan else { return nil }
        return createPlan(configuration: current.configuration, profile: profile)
    }

    func deletePlan() {
        store.deleteAll(.trainingPlan)
        plan = nil
    }

    func deloadNow() {
        guard var current = plan, let next = nextSlot, !current.isDeload(week: next.week) else { return }
        if next.day == 0 {
            current.earlyDeloadAfterWeek = next.week - 1
        } else {
            current.earlyDeloadAfterWeek = next.week
            for day in next.day..<current.daysPerWeek {
                current.skippedSlots.append(SessionSlot(week: next.week, day: day))
            }
        }
        save(current)
    }

    func skip(_ slot: SessionSlot) {
        guard var current = plan else { return }
        current.skippedSlots.append(slot)
        save(current)
    }

    /// Replaces an exercise for the rest of the mesocycle.
    func replaceExercise(_ plannedID: UUID, with exercise: Exercise) {
        guard var current = plan else { return }
        for sessionIndex in current.sessions.indices {
            for exerciseIndex in current.sessions[sessionIndex].exercises.indices
            where current.sessions[sessionIndex].exercises[exerciseIndex].id == plannedID {
                current.sessions[sessionIndex].exercises[exerciseIndex].exercise = exercise
            }
        }
        save(current)
    }

    private func save(_ updated: TrainingPlan) {
        store.upsert(updated, kind: .trainingPlan, id: updated.id, sortDate: updated.createdAt)
        plan = updated
    }

    // MARK: - Progress

    var completedSlots: Set<SessionSlot> {
        guard let plan else { return [] }
        return Set(workouts.history.compactMap { workout in
            guard workout.isCompleted,
                  let ref = workout.programSession,
                  ref.planID == plan.id,
                  ref.mesocycle == plan.mesocycle else { return nil }
            return SessionSlot(week: ref.week, day: ref.day)
        })
    }

    var nextSlot: SessionSlot? {
        plan?.nextSlot(completed: completedSlots)
    }

    var isMesocycleComplete: Bool {
        plan != nil && nextSlot == nil
    }

    var fatigue: FatigueMonitor.Assessment? {
        guard let plan else { return nil }
        let unit = GymSettings.shared.preferredWeightUnit
        var byExercise: [String: [ExerciseExposure]] = [:]
        for session in plan.sessions {
            for planned in session.exercises {
                byExercise[planned.exercise.lookupKey] = exposures(for: planned.exercise.name, limit: 6)
            }
        }
        return FatigueMonitor.assess(plan: plan, exposuresByExercise: byExercise, unit: unit)
    }

    func exposures(for exerciseName: String, limit: Int = 6) -> [ExerciseExposure] {
        let key = Exercise.lookupKey(for: exerciseName)
        var result: [ExerciseExposure] = []
        for workout in workouts.history.reversed() where workout.isCompleted {
            guard let exercise = workout.exercises.first(where: { $0.exercise.lookupKey == key && $0.hasCompletedWorkingSet }) else { continue }
            result.append(ExerciseExposure(
                exercise: exercise,
                unit: workout.weightUnit,
                date: workout.historyDate,
                isDeload: workout.isDeload,
                programSession: workout.programSession
            ))
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: - Building workouts

    private func builder() -> WorkoutBuilder {
        WorkoutBuilder(
            progression: ProgressionEngine(rounding: GymSettings.shared),
            unit: GymSettings.shared.preferredWeightUnit,
            history: { [weak self] name in self?.exposures(for: name) ?? [] }
        )
    }

    /// Sets for a planned exercise in a week, holding volume flat for muscles that are regressing.
    func plannedSets(_ planned: PlannedExercise, week: Int, regressingMuscles: Set<MuscleGroup>) -> Int {
        guard let plan else { return 0 }
        let sets = planned.sets(forWeek: week, accumulationWeeks: plan.accumulationWeeks)
        if !plan.isDeload(week: week), week > 0, regressingMuscles.contains(planned.targetMuscle) {
            return min(sets, planned.sets(forWeek: week - 1, accumulationWeeks: plan.accumulationWeeks))
        }
        return sets
    }

    /// The workout for a plan slot (normally `nextSlot`).
    func workout(for slot: SessionSlot) -> Workout? {
        guard let plan, let session = plan.session(day: slot.day) else { return nil }
        let regressing = fatigue?.regressingMuscles ?? []
        let rir = plan.targetRIR(week: slot.week)

        let slots = session.exercises.map { planned in
            WorkoutBuilder.Slot(
                exercise: planned.exercise,
                sets: plannedSets(planned, week: slot.week, regressingMuscles: regressing),
                scheme: planned.repScheme,
                targetRIR: rir
            )
        }

        let phase: WorkoutBuilder.Phase
        if plan.isDeload(week: slot.week) {
            phase = .deload(lateInWeek: slot.day >= (plan.daysPerWeek + 1) / 2, firstWeekLoads: firstWeekLoads(plan: plan))
        } else {
            let lastWeek = plan.earlyDeloadAfterWeek ?? (plan.accumulationWeeks - 1)
            phase = .accumulation(isFinalWeek: slot.week >= lastWeek)
        }

        let weekLabel = plan.isDeload(week: slot.week) ? "Deload" : "Week \(slot.week + 1)"
        var workout = builder().build(
            name: "\(session.focus.name) · \(weekLabel)",
            slots: slots,
            phase: phase,
            techniques: plan.configuration.techniques,
            programSession: ProgramSessionRef(planID: plan.id, mesocycle: plan.mesocycle, week: slot.week, day: slot.day),
            allowSupersets: plan.configuration.techniques.supersetMode == .required
        )
        if let rir {
            workout.notes = EffortSchedule.describe(rir: rir) + " on working sets."
        } else {
            workout.notes = "Deload week: lighter loads and fewer sets so fatigue can dissipate."
        }
        return workout
    }

    private func firstWeekLoads(plan: TrainingPlan) -> [String: Double] {
        let unit = GymSettings.shared.preferredWeightUnit
        var loads: [String: Double] = [:]
        for workout in workouts.history where workout.isCompleted {
            guard let ref = workout.programSession, ref.planID == plan.id, ref.mesocycle == plan.mesocycle, ref.week == 0 else { continue }
            for exercise in workout.exercises {
                let top = exercise.sets
                    .filter { $0.isCompleted && $0.setType != .warmup }
                    .compactMap { $0.weight.map { WeightUnit.convert($0, from: workout.weightUnit, to: unit) } }
                    .max()
                if let top { loads[exercise.exercise.lookupKey] = max(loads[exercise.exercise.lookupKey] ?? 0, top) }
            }
        }
        return loads
    }

    /// A one-off workout outside the plan, sized to fit `minutes`.
    func quickWorkout(
        focus: SessionFocus,
        minutes: Int,
        isDeload: Bool,
        profile: UserProfile?
    ) -> Workout {
        let preferences = profile?.workoutPreferences ?? WorkoutPreferences()
        let style = preferences.trainingStyle
        let selector = ExerciseSelector.standard(environment: .current(profile: profile))
        let budget = MesocyclePlanner.setBudget(minutes: minutes)
        let muscles = focus.muscles
        let shares = MesocyclePlanner.distribute(budget, across: muscles.count)
        let seed = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0

        var used = Set<String>()
        var picks: [(Exercise, MuscleGroup, Int)] = []
        for (index, muscle) in muscles.enumerated() {
            let landmarks = VolumeLandmarks.forMuscle(muscle)
            let cap = max(2, min(shares[index], max(landmarks.mavHigh / 2, 3), MesocyclePlanner.maxSetsPerMusclePerSession))
            let count = cap > 4 ? 2 : 1
            let chosen = selector.select(count: count, for: muscle, sessionMuscles: Set(muscles), excluding: used, seed: seed)
            let perExercise = MesocyclePlanner.distribute(cap, across: max(chosen.count, 1))
            for (offset, exercise) in chosen.enumerated() {
                used.insert(exercise.lookupKey)
                picks.append((exercise, muscle, max(perExercise[offset], 2)))
            }
        }
        picks.sort { lhs, rhs in
            if lhs.0.isCompound != rhs.0.isCompound { return lhs.0.isCompound }
            return lhs.1.sessionPriority < rhs.1.sessionPriority
        }

        var firstCompound = true
        let slots = picks.map { exercise, _, sets -> WorkoutBuilder.Slot in
            let isFirst = exercise.isCompound && firstCompound
            if isFirst { firstCompound = false }
            let scheme = RepScheme.make(for: exercise, style: style, isFirstCompoundOfSession: isFirst, preferredRest: preferences.preferredRestTime)
            return WorkoutBuilder.Slot(exercise: exercise, sets: isDeload ? max(1, (sets + 1) / 2) : sets, scheme: scheme, targetRIR: isDeload ? nil : 2)
        }

        var workout = builder().build(
            name: isDeload ? "\(focus.name) · Deload" : focus.name,
            slots: slots,
            phase: isDeload ? .deload(lateInWeek: true, firstWeekLoads: [:]) : .accumulation(isFinalWeek: false),
            techniques: preferences.advancedTechniqueSettings,
            programSession: nil,
            allowSupersets: preferences.advancedTechniqueSettings.supersetMode == .required
        )
        workout.notes = isDeload
            ? "Deload: lighter loads and fewer sets."
            : EffortSchedule.describe(rir: 2) + " on working sets."
        return workout
    }

    // MARK: - Suggestions for ad-hoc exercises

    /// Suggested load for an exercise added outside a plan, using its recent history.
    func suggestion(for exercise: Exercise, style: TrainingStyle) -> LoadPrescription {
        let scheme = RepScheme.make(for: exercise, style: style, isFirstCompoundOfSession: false, preferredRest: 90)
        return ProgressionEngine(rounding: GymSettings.shared).prescribe(
            exercise: exercise,
            scheme: scheme,
            history: exposures(for: exercise.name),
            unit: GymSettings.shared.preferredWeightUnit
        )
    }
}
