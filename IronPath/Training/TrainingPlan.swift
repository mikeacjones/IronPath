import Foundation

/// Inputs that shape a mesocycle.
struct PlanConfiguration: Codable, Hashable {
    var daysPerWeek: Int
    var sessionMinutes: Int
    var trainingStyle: TrainingStyle
    var split: WorkoutSplit
    var experience: FitnessLevel
    var techniques: AdvancedTechniqueSettings
    var preferredRest: Int
    /// Weeks of progressively harder training before the deload week.
    var accumulationWeeks: Int

    init(
        daysPerWeek: Int,
        sessionMinutes: Int,
        trainingStyle: TrainingStyle,
        split: WorkoutSplit,
        experience: FitnessLevel,
        techniques: AdvancedTechniqueSettings,
        preferredRest: Int,
        accumulationWeeks: Int = 4
    ) {
        self.daysPerWeek = min(max(daysPerWeek, 2), 6)
        self.sessionMinutes = min(max(sessionMinutes, 30), 120)
        self.trainingStyle = trainingStyle
        self.split = split
        self.experience = experience
        self.techniques = techniques
        self.preferredRest = preferredRest
        self.accumulationWeeks = min(max(accumulationWeeks, 3), 6)
    }

    init(profile: UserProfile, accumulationWeeks: Int = 4) {
        let preferences = profile.workoutPreferences
        self.init(
            daysPerWeek: preferences.workoutsPerWeek,
            sessionMinutes: preferences.preferredWorkoutDuration,
            trainingStyle: preferences.trainingStyle,
            split: preferences.workoutSplit,
            experience: profile.fitnessLevel,
            techniques: preferences.advancedTechniqueSettings,
            preferredRest: preferences.preferredRestTime,
            accumulationWeeks: accumulationWeeks
        )
    }
}

/// An exercise slot in a planned session, fixed for the whole mesocycle.
struct PlannedExercise: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var exercise: Exercise
    var targetMuscle: MuscleGroup
    var repScheme: RepScheme
    /// Working sets for each accumulation week.
    var setsByWeek: [Int]

    var deloadSets: Int {
        max(1, ((setsByWeek.first ?? 2) + 1) / 2)
    }

    func sets(forWeek week: Int, accumulationWeeks: Int) -> Int {
        if week >= accumulationWeeks { return deloadSets }
        return setsByWeek[safe: week] ?? setsByWeek.last ?? 2
    }
}

struct PlannedSession: Codable, Hashable, Identifiable {
    var id: Int { day }
    var day: Int
    var focus: SessionFocus
    var exercises: [PlannedExercise]
}

struct SessionSlot: Codable, Hashable, Comparable {
    var week: Int
    var day: Int

    static func < (lhs: SessionSlot, rhs: SessionSlot) -> Bool {
        (lhs.week, lhs.day) < (rhs.week, rhs.day)
    }
}

/// A mesocycle: several weeks of rising volume and effort followed by a deload week.
struct TrainingPlan: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    /// Zero-based count of mesocycles run with this app; seeds exercise rotation.
    var mesocycle: Int
    var configuration: PlanConfiguration
    var sessions: [PlannedSession]
    /// Planned weekly direct sets per muscle for each accumulation week.
    var weeklyTargets: [MuscleGroup: [Int]]
    /// When set, the deload starts right after this week instead of after the last accumulation week.
    var earlyDeloadAfterWeek: Int?
    var skippedSlots: [SessionSlot] = []

    var accumulationWeeks: Int { configuration.accumulationWeeks }
    var deloadWeek: Int { accumulationWeeks }
    var totalWeeks: Int { accumulationWeeks + 1 }
    var daysPerWeek: Int { sessions.count }

    var name: String {
        "Mesocycle \(mesocycle + 1)"
    }

    func isDeload(week: Int) -> Bool {
        week >= deloadWeek
    }

    func targetRIR(week: Int) -> Int? {
        isDeload(week: week) ? nil : EffortSchedule.targetRIR(week: week, accumulationWeeks: accumulationWeeks, experience: configuration.experience)
    }

    /// All slots in training order, honoring an early deload.
    var orderedSlots: [SessionSlot] {
        var slots: [SessionSlot] = []
        for week in 0..<totalWeeks {
            if let early = earlyDeloadAfterWeek, week > early, week < deloadWeek { continue }
            for day in 0..<daysPerWeek {
                slots.append(SessionSlot(week: week, day: day))
            }
        }
        return slots
    }

    /// The next session to train given which sessions have been logged.
    func nextSlot(completed: Set<SessionSlot>) -> SessionSlot? {
        let skipped = Set(skippedSlots)
        return orderedSlots.first { !completed.contains($0) && !skipped.contains($0) }
    }

    func session(day: Int) -> PlannedSession? {
        sessions.first { $0.day == day }
    }
}

extension TrainingPlan {
    /// Weekly targets are encoded with string keys so the JSON stays readable and tolerant of
    /// muscle renames.
    private enum CodingKeys: String, CodingKey {
        case id, createdAt, mesocycle, configuration, sessions, weeklyTargets, earlyDeloadAfterWeek, skippedSlots
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        mesocycle = try container.decodeIfPresent(Int.self, forKey: .mesocycle) ?? 0
        configuration = try container.decode(PlanConfiguration.self, forKey: .configuration)
        sessions = try container.decode([PlannedSession].self, forKey: .sessions)
        let rawTargets = try container.decodeIfPresent([String: [Int]].self, forKey: .weeklyTargets) ?? [:]
        weeklyTargets = Dictionary(uniqueKeysWithValues: rawTargets.compactMap { key, value in
            MuscleGroup(rawValue: key).map { ($0, value) }
        })
        earlyDeloadAfterWeek = try container.decodeIfPresent(Int.self, forKey: .earlyDeloadAfterWeek)
        skippedSlots = try container.decodeIfPresent([SessionSlot].self, forKey: .skippedSlots) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(mesocycle, forKey: .mesocycle)
        try container.encode(configuration, forKey: .configuration)
        try container.encode(sessions, forKey: .sessions)
        try container.encode(Dictionary(uniqueKeysWithValues: weeklyTargets.map { ($0.key.rawValue, $0.value) }), forKey: .weeklyTargets)
        try container.encodeIfPresent(earlyDeloadAfterWeek, forKey: .earlyDeloadAfterWeek)
        try container.encode(skippedSlots, forKey: .skippedSlots)
    }
}

extension TrainingPlan {
    /// Muscles whose peak week falls short of their starting volume target, which only happens
    /// when sessions are too short to fit the work.
    var cappedMuscles: [MuscleGroup] {
        MuscleGroup.programmable.filter { muscle in
            guard let peak = weeklyTargets[muscle]?.last else { return false }
            return peak < VolumeLandmarks.forMuscle(muscle).startingSets(for: configuration.experience)
        }
    }

    /// Explains how session length limits this plan's volume, or nil when it doesn't.
    var volumeCapNote: String? {
        let short = cappedMuscles
        let rising = weeklyTargets.values.contains { ($0.last ?? 0) > ($0.first ?? 0) }

        var sentences: [String] = []
        if !short.isEmpty {
            let names = short.map { $0.rawValue.lowercased() }
            let list = names.count <= 2 ? names.joined(separator: " and ") : names.dropLast().joined(separator: ", ") + ", and " + names.last!
            sentences.append("\(configuration.sessionMinutes)-minute sessions can't fit enough sets for \(list) to grow reliably.")
        }
        if !rising {
            sentences.append("Sessions are full from the first week, so sets can't climb across the mesocycle; progress comes from load, reps, and effort instead.")
        }
        guard !sentences.isEmpty else { return nil }
        sentences.append("Longer sessions or another training day would fix this.")
        return sentences.joined(separator: " ")
    }
}
