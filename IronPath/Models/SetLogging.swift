import Foundation

/// Set Logging: what happens when a lifter completes or un-completes a set.
///
/// `log` answers "this happened to this set; what is the new state and what follows?" as a pure
/// function. `carryOut` performs the timer follow-ups; navigation stays with the caller.
enum SetLogging {

    // MARK: - Interface

    /// What the lifter did to one set.
    enum Event: Equatable, Sendable {
        /// Began a timed set's clock.
        case start
        case complete(Entry = .init(), part: Int? = nil)
        case uncomplete(part: Int? = nil)
    }

    /// What the lifter entered. nil keeps what is recorded, else falls back to the target.
    struct Entry: Equatable, Sendable {
        /// In the unit in effect, already parsed. For a drop it is the drop's weight; ignored for
        /// timed sets.
        var weight: Double?
        /// For a drop or rest-pause part it is that part's reps.
        var reps: Int?
        /// Timed sets only.
        var duration: TimeInterval?

        init(weight: Double? = nil, reps: Int? = nil, duration: TimeInterval? = nil) {
            self.weight = weight
            self.reps = reps
            self.duration = duration
        }
    }

    /// Where logging happens. Pending workouts have no session: nothing is logged.
    enum Session: Sendable {
        /// A snapshot supplying group membership and the other exercises.
        case live(in: Workout)
        /// No follow-ups, ever.
        case historical
    }

    struct Outcome: Equatable, Sendable {
        let exercise: WorkoutExercise
        let followUps: [FollowUp]
    }

    enum FollowUp: Equatable, Sendable {
        case stopRest
        /// After a set, or a rest-pause pause.
        case rest(TimeInterval, exerciseName: String, setNumber: Int)
        case roundRest(TimeInterval, ExerciseGroupType, exerciseNames: [String], completedRound: Int)
        /// Next exercise in the superset.
        case moveTo(WorkoutExercise.ID)
        /// Whole superset complete.
        case leaveGroup
    }

    enum GroupMove: Equatable, Sendable {
        case next(WorkoutExercise.ID)
        case finished
    }

    /// Pure. Applies `event` to the set and works out what follows from it.
    ///
    /// An unknown set id or out-of-range part returns the exercise unchanged with no follow-ups.
    static func log(
        _ event: Event,
        on setID: ExerciseSet.ID,
        of exercise: WorkoutExercise,
        in session: Session,
        at date: Date = Date()
    ) -> Outcome {
        let unchanged = Outcome(exercise: exercise, followUps: [])

        guard let index = exercise.sets.firstIndex(where: { $0.id == setID }) else {
            assertionFailure("SetLogging: no set \(setID) in \(exercise.exercise.name)")
            return unchanged
        }

        let before = exercise.sets[index]
        var after = before
        let rule = rule(for: before.setType)

        switch event {
        case .start:
            break
        case let .complete(entry, part):
            guard rule.complete(&after, entry: entry, part: part, at: date) else {
                assertionFailure("SetLogging: part \(String(describing: part)) out of range")
                return unchanged
            }
        case let .uncomplete(part):
            guard rule.uncomplete(&after, part: part) else {
                assertionFailure("SetLogging: part \(String(describing: part)) out of range")
                return unchanged
            }
        }

        var updated = exercise
        updated.sets[index] = after

        guard case let .live(workout) = session else {
            return Outcome(exercise: updated, followUps: [])
        }

        let followUps: [FollowUp]
        switch event {
        case .start, .uncomplete:
            followUps = [.stopRest]
        case let .complete(_, part):
            if let pause = pauseFollowUp(from: before, to: after, part: part, exercise: updated) {
                followUps = [pause]
            } else {
                followUps = Self.endingPause(
                    of: after,
                    completionFollowUps(from: before, to: after, index: index, of: updated, in: workout)
                )
            }
        }
        return Outcome(exercise: updated, followUps: followUps)
    }

    /// Performs timer follow-ups in order and returns the navigation the caller owns.
    @MainActor @discardableResult
    static func carryOut(_ followUps: [FollowUp], rest: RestTimerManaging) -> GroupMove? {
        var move: GroupMove?
        for followUp in followUps {
            switch followUp {
            case .stopRest:
                // skipTimer, not stopTimer: only skipTimer cancels the pending notification.
                rest.skipTimer()
            case let .rest(duration, exerciseName, setNumber):
                rest.startTimer(duration: duration, exerciseName: exerciseName, setNumber: setNumber)
            case let .roundRest(duration, groupType, exerciseNames, completedRound):
                rest.startGroupTimer(
                    duration: duration,
                    groupType: groupType,
                    exerciseNames: exerciseNames,
                    completedRound: completedRound
                )
            case let .moveTo(id):
                move = .next(id)
            case .leaveGroup:
                move = .finished
            }
        }
        return move
    }

    // MARK: - Rest and superset policy

    /// Rest and superset policy, written once above the per-set-type rules.
    /// `exercise` is the new state, `index` the position of the completed set in it.
    private static func completionFollowUps(
        from before: ExerciseSet,
        to after: ExerciseSet,
        index: Int,
        of exercise: WorkoutExercise,
        in workout: Workout
    ) -> [FollowUp] {
        // Set-level follow-ups fire once, on the incomplete-to-complete transition of the whole set.
        guard after.isCompleted else { return [] }
        guard !before.isCompleted else { return [] }

        let isLastSet = index == exercise.sets.count - 1
        let setRest = FollowUp.rest(
            after.restPeriod, exerciseName: exercise.exercise.name, setNumber: after.setNumber
        )

        // Warm-up sets keep their own rest and never advance a superset.
        if after.setType == .warmup {
            return isLastSet ? [] : [setRest]
        }

        guard let group = workout.group(for: exercise.id) else {
            return isLastSet ? [] : [setRest]
        }

        guard let next = workout.nextInGroup(after: exercise.id) else {
            return [.leaveGroup]
        }

        var followUps: [FollowUp] = []
        if next.wrapsAround {
            // The round number counts warm-up sets that were completed.
            followUps.append(.roundRest(
                group.restAfterGroup,
                group.groupType,
                exerciseNames: [next.exercise.exercise.name, exercise.exercise.name],
                completedRound: exercise.sets.filter { $0.isCompleted }.count
            ))
        }
        followUps.append(.moveTo(next.exercise.id))
        return followUps
    }

    /// A rest-pause set that has just completed may still have its between-mini-set pause
    /// running. When nothing that follows starts a new rest (the last set, or a superset
    /// move), stop it: the pause belongs to the set, which is now done. Found in the simulator.
    private static func endingPause(of set: ExerciseSet, _ followUps: [FollowUp]) -> [FollowUp] {
        guard set.setType == .restPause, set.isCompleted else { return followUps }
        let startsRest = followUps.contains {
            switch $0 {
            case .rest, .roundRest: return true
            default: return false
            }
        }
        return startsRest ? followUps : [.stopRest] + followUps
    }

    /// The pause between rest-pause mini-sets: a non-final mini-set that has just been completed
    /// while the set as a whole is still open.
    private static func pauseFollowUp(
        from before: ExerciseSet,
        to after: ExerciseSet,
        part: Int?,
        exercise: WorkoutExercise
    ) -> FollowUp? {
        guard after.setType == .restPause,
              !after.isCompleted,
              let part,
              let beforeParts = before.restPauseConfig?.miniSets,
              let afterConfig = after.restPauseConfig,
              part < afterConfig.miniSets.count - 1,
              !beforeParts[part].isCompleted,
              afterConfig.miniSets[part].isCompleted
        else { return nil }
        return .rest(
            afterConfig.pauseDuration, exerciseName: exercise.exercise.name, setNumber: after.setNumber
        )
    }

    // MARK: - Per-set-type rules (internal seam)

    /// What recording a completion does to one set. Rules never see timers.
    private protocol SetRule {
        /// Returns false when `part` is out of range, leaving `set` unspecified.
        func complete(_ set: inout ExerciseSet, entry: Entry, part: Int?, at date: Date) -> Bool
        func uncomplete(_ set: inout ExerciseSet, part: Int?) -> Bool
    }

    private static func rule(for type: SetType) -> SetRule {
        switch type {
        case .standard, .warmup: return RepsRule()
        case .dropSet: return DropRule()
        case .restPause: return RestPauseRule()
        case .timed: return TimedRule()
        }
    }

    /// Standard and warm-up sets. `part` is ignored.
    private struct RepsRule: SetRule {
        func complete(_ set: inout ExerciseSet, entry: Entry, part: Int?, at date: Date) -> Bool {
            if let weight = entry.weight {
                set.weight = weight
            }
            set.actualReps = entry.reps ?? set.actualReps ?? set.targetReps
            set.completedAt = date
            return true
        }

        func uncomplete(_ set: inout ExerciseSet, part: Int?) -> Bool {
            set.completedAt = nil
            return true
        }
    }

    /// Timed sets complete through a measured duration. `part` is ignored.
    private struct TimedRule: SetRule {
        func complete(_ set: inout ExerciseSet, entry: Entry, part: Int?, at date: Date) -> Bool {
            var config = set.timedSetConfig ?? TimedSetConfig(targetDuration: 30)
            config.actualDuration = entry.duration ?? config.actualDuration ?? config.targetDuration
            set.timedSetConfig = config
            set.actualReps = nil
            set.completedAt = date
            return true
        }

        func uncomplete(_ set: inout ExerciseSet, part: Int?) -> Bool {
            set.completedAt = nil
            set.timedSetConfig?.actualDuration = nil
            return true
        }
    }

    /// `part` indexes a drop. Without a part, every remaining drop completes at its target.
    private struct DropRule: SetRule {
        func complete(_ set: inout ExerciseSet, entry: Entry, part: Int?, at date: Date) -> Bool {
            guard var config = set.dropSetConfig else {
                return RepsRule().complete(&set, entry: entry, part: nil, at: date)
            }
            guard let indices = partIndices(part, count: config.drops.count, remaining: { !config.drops[$0].isCompleted })
            else { return false }

            for i in indices {
                let given = part == nil ? Entry() : entry
                config.drops[i].actualWeight = given.weight ?? config.drops[i].actualWeight ?? config.drops[i].targetWeight
                config.drops[i].actualReps = given.reps ?? config.drops[i].actualReps ?? config.drops[i].targetReps
                config.drops[i].completedAt = date
            }
            set.dropSetConfig = config
            set.completedAt = config.drops.allSatisfy { $0.isCompleted } ? date : nil
            return true
        }

        func uncomplete(_ set: inout ExerciseSet, part: Int?) -> Bool {
            guard var config = set.dropSetConfig else {
                return RepsRule().uncomplete(&set, part: nil)
            }
            guard let indices = partIndices(part, count: config.drops.count, remaining: { _ in true })
            else { return false }

            for i in indices {
                config.drops[i].completedAt = nil
            }
            set.dropSetConfig = config
            set.completedAt = nil
            return true
        }
    }

    /// `part` indexes a mini-set. Without a part, every remaining mini-set completes at its target.
    /// The weight is the set's.
    private struct RestPauseRule: SetRule {
        func complete(_ set: inout ExerciseSet, entry: Entry, part: Int?, at date: Date) -> Bool {
            guard var config = set.restPauseConfig else {
                return RepsRule().complete(&set, entry: entry, part: nil, at: date)
            }
            guard let indices = partIndices(part, count: config.miniSets.count, remaining: { !config.miniSets[$0].isCompleted })
            else { return false }

            if let weight = entry.weight {
                set.weight = weight
            }
            for i in indices {
                let reps = part == nil ? nil : entry.reps
                config.miniSets[i].actualReps = reps ?? config.miniSets[i].actualReps ?? config.miniSets[i].targetReps
                config.miniSets[i].completedAt = date
            }
            set.restPauseConfig = config
            set.completedAt = config.miniSets.allSatisfy { $0.isCompleted } ? date : nil
            return true
        }

        func uncomplete(_ set: inout ExerciseSet, part: Int?) -> Bool {
            guard var config = set.restPauseConfig else {
                return RepsRule().uncomplete(&set, part: nil)
            }
            guard let indices = partIndices(part, count: config.miniSets.count, remaining: { _ in true })
            else { return false }

            for i in indices {
                config.miniSets[i].completedAt = nil
            }
            set.restPauseConfig = config
            set.completedAt = nil
            return true
        }
    }

    /// The parts an event addresses: the one named, or every one `remaining` accepts. nil when the
    /// named part does not exist.
    private static func partIndices(_ part: Int?, count: Int, remaining: (Int) -> Bool) -> [Int]? {
        if let part {
            return (0..<count).contains(part) ? [part] : nil
        }
        return (0..<count).filter(remaining)
    }
}
