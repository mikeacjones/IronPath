import SwiftUI

/// Overview of the active mesocycle: schedule, effort by week, and weekly volume per muscle
/// against its landmarks.
struct TrainingPlanView: View {
    @Environment(AppState.self) private var appState
    @Environment(DependencyContainer.self) private var dependencies
    @State private var showSetup = false
    @State private var showDeleteConfirmation = false
    @State private var showDeloadConfirmation = false

    private var manager: TrainingPlanManager { dependencies.trainingPlanManager }

    var body: some View {
        Group {
            if let plan = manager.plan {
                List {
                    scheduleSection(plan)
                    volumeSection(plan)
                    ForEach(plan.sessions) { session in
                        sessionSection(session, plan: plan)
                    }
                    actionsSection(plan)
                }
            } else {
                ContentUnavailableView("No Plan", systemImage: "calendar", description: Text("Create a plan from the Workout tab."))
            }
        }
        .navigationTitle(manager.plan?.name ?? "Plan")
        .sheet(isPresented: $showSetup) {
            PlanSetupView()
                .environment(appState)
                .environment(dependencies)
        }
        .confirmationDialog("End this plan?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("End Plan", role: .destructive) { manager.deletePlan() }
        } message: {
            Text("Logged workouts stay in your history.")
        }
    }

    private func scheduleSection(_ plan: TrainingPlan) -> some View {
        let completed = manager.completedSlots
        let next = manager.nextSlot
        return Section {
            ForEach(0..<plan.totalWeeks, id: \.self) { week in
                let skippedWeek = plan.earlyDeloadAfterWeek.map { week > $0 && week < plan.deloadWeek } ?? false
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.isDeload(week: week) ? "Deload" : "Week \(week + 1)")
                            .font(.subheadline.weight(next?.week == week ? .bold : .regular))
                        Text(plan.targetRIR(week: week).map { "\($0) \($0 == 1 ? "rep" : "reps") in reserve" } ?? "Half sets, lighter loads")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if skippedWeek {
                        Text("Skipped").font(.caption).foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 4) {
                            ForEach(0..<plan.daysPerWeek, id: \.self) { day in
                                let slot = SessionSlot(week: week, day: day)
                                Circle()
                                    .fill(completed.contains(slot) ? Color.green : (plan.skippedSlots.contains(slot) ? Color.gray.opacity(0.4) : (slot == next ? Color.blue : Color(.systemGray5))))
                                    .frame(width: 10, height: 10)
                            }
                        }
                        .accessibilityElement()
                        .accessibilityLabel("\((0..<plan.daysPerWeek).filter { completed.contains(SessionSlot(week: week, day: $0)) }.count) of \(plan.daysPerWeek) sessions done")
                    }
                }
            }
        } header: {
            Text("Schedule")
        } footer: {
            if let note = SplitTemplates.adjustmentNote(for: plan.configuration.split, daysPerWeek: plan.configuration.daysPerWeek) {
                Text(note)
            }
        }
    }

    private func volumeSection(_ plan: TrainingPlan) -> some View {
        let week = min(manager.nextSlot?.week ?? plan.accumulationWeeks - 1, plan.accumulationWeeks - 1)
        let regressing = manager.fatigue?.regressingMuscles ?? []
        let muscles = MuscleGroup.programmable.filter { plan.weeklyTargets[$0] != nil }
        return Section {
            ForEach(muscles, id: \.self) { muscle in
                let sets = plan.weeklyTargets[muscle]?[safe: week] ?? 0
                let landmarks = VolumeLandmarks.forMuscle(muscle)
                VolumeRow(muscle: muscle, sets: sets, landmarks: landmarks, isRegressing: regressing.contains(muscle))
            }
        } header: {
            Text("Weekly Sets · Week \(week + 1)")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("The tick marks the minimum effective volume, the shaded band is the most productive range, and the bar ends at the most you can recover from. Volume starts near the tick and climbs each week. Muscles marked with a warning are losing performance, so their volume holds steady.")
                if let note = cappedVolumeNote(plan) {
                    Text(note)
                }
            }
        }
    }

    /// Names muscles whose peak week still falls short of their starting volume target,
    /// which only happens when sessions are too short to fit the work.
    private func cappedVolumeNote(_ plan: TrainingPlan) -> String? {
        let minutes = plan.configuration.sessionMinutes
        let short = MuscleGroup.programmable.filter { muscle in
            guard let peak = plan.weeklyTargets[muscle]?.last else { return false }
            return peak < VolumeLandmarks.forMuscle(muscle).startingSets(for: plan.configuration.experience)
        }
        let rising = plan.weeklyTargets.values.contains { ($0.last ?? 0) > ($0.first ?? 0) }

        var sentences: [String] = []
        if !short.isEmpty {
            let names = short.map { $0.rawValue.lowercased() }
            let list = names.count <= 2 ? names.joined(separator: " and ") : names.dropLast().joined(separator: ", ") + ", and " + names.last!
            sentences.append("\(minutes)-minute sessions can't fit enough sets for \(list) to grow reliably.")
        }
        if !rising {
            sentences.append("Sessions are full from the first week, so sets can't climb across the mesocycle; progress comes from load, reps, and effort instead.")
        }
        guard !sentences.isEmpty else { return nil }
        sentences.append("Longer sessions or another training day would fix this.")
        return sentences.joined(separator: " ")
    }

    private func sessionSection(_ session: PlannedSession, plan: TrainingPlan) -> some View {
        let week = manager.nextSlot?.week ?? 0
        return Section(session.focus.name) {
            ForEach(session.exercises) { planned in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(planned.exercise.name)
                            .font(.subheadline)
                        Text("\(planned.targetMuscle.rawValue) · \(planned.repScheme.lower)–\(planned.repScheme.upper) reps · \(planned.repScheme.restSeconds / 60):\(String(format: "%02d", planned.repScheme.restSeconds % 60)) rest")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(planned.sets(forWeek: week, accumulationWeeks: plan.accumulationWeeks)) sets")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func actionsSection(_ plan: TrainingPlan) -> some View {
        Section {
            if let next = manager.nextSlot, !plan.isDeload(week: next.week) {
                Button("Deload Now") { showDeloadConfirmation = true }
                    .confirmationDialog("Start the deload now?", isPresented: $showDeloadConfirmation, titleVisibility: .visible) {
                        Button("Deload Now") { manager.deloadNow() }
                        Button("Cancel", role: .cancel) { }
                    } message: {
                        Text("The rest of this mesocycle is skipped. Use this when joints ache, performance keeps dropping, or you can't recover between sessions.")
                    }
            }
            Button("Rebuild Plan…") { showSetup = true }
            Button("End Plan", role: .destructive) { showDeleteConfirmation = true }
        } footer: {
            Text("Rebuilding starts a fresh mesocycle with new settings and rotated exercises.")
        }
    }
}

private struct VolumeRow: View {
    let muscle: MuscleGroup
    let sets: Int
    let landmarks: VolumeLandmarks
    let isRegressing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(muscle.rawValue).font(.subheadline)
                if isRegressing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Performance dropping")
                }
                Spacer()
                Text("\(sets) sets").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                let maxValue = Double(max(landmarks.mrv, 1))
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemGray5))
                    Rectangle()
                        .fill(Color.green.opacity(0.25))
                        .frame(width: width * Double(landmarks.mavHigh - landmarks.mavLow) / maxValue)
                        .offset(x: width * Double(landmarks.mavLow) / maxValue)
                    Capsule()
                        .fill(Color.blue)
                        .frame(width: max(4, width * min(Double(sets), maxValue) / maxValue))
                    if landmarks.mev > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(0.6))
                            .frame(width: 2, height: 12)
                            .offset(x: width * Double(landmarks.mev) / maxValue - 1)
                    }
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(sets) sets per week. Minimum effective \(landmarks.mev), productive range \(landmarks.mavLow) to \(landmarks.mavHigh), maximum \(landmarks.mrv).")
    }
}
