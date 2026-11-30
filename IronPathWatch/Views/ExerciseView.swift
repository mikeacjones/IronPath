import SwiftUI

/// Logs one exercise set by set. The Digital Crown adjusts whichever value is focused.
struct ExerciseView: View {
    @Environment(WatchWorkoutStore.self) private var store
    let exerciseIndex: Int
    let onNextExercise: (Int) -> Void
    let onFinish: () -> Void

    /// A set the lifter tapped to log out of order or redo; otherwise the next unlogged one.
    @State private var selected: WatchStepPosition?

    var body: some View {
        if let session = store.session, session.exercises.indices.contains(exerciseIndex) {
            let exercise = session.exercises[exerciseIndex]
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(exercise.name)
                        .font(.headline)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)

                    if let position = selected ?? session.nextPosition(inExercise: exerciseIndex) {
                        SetLogger(session: session, position: position) { weight, reps, seconds in
                            store.log(position, weight: weight, reps: reps, seconds: seconds)
                            selected = nil
                        }
                        .id(position)
                    } else {
                        ExerciseComplete(
                            next: session.nextPosition(startingAt: exerciseIndex).map { session.exercises[$0.exercise] },
                            onNext: {
                                if let next = session.nextPosition(startingAt: exerciseIndex) {
                                    onNextExercise(next.exercise)
                                }
                            },
                            onFinish: onFinish
                        )
                    }

                    if let note = exercise.note {
                        Text(note)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    SetList(exercise: exercise, unit: session.weightUnit, highlighted: selected ?? session.nextPosition(inExercise: exerciseIndex)) { setIndex in
                        let set = exercise.sets[setIndex]
                        let step = set.steps.firstIndex(where: { !$0.isLogged }) ?? 0
                        selected = WatchStepPosition(exercise: exerciseIndex, set: setIndex, step: step)
                    }
                }
            }
            .navigationTitle("\(exercise.loggedSetCount)/\(exercise.sets.count)")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Logging

private struct SetLogger: View {
    private enum Field { case weight, reps, seconds }

    let session: WatchSession
    let position: WatchStepPosition
    let onLog: (Double?, Int?, Int?) -> Void

    @State private var weight: Double = 0
    @State private var reps: Double = 0
    @State private var seconds: Double = 0
    /// Which value the Digital Crown changes. Tapping a tile selects it.
    @State private var field: Field = .reps
    @FocusState private var crownFocused: Bool
    @State private var crownDetents: Double = 0

    private var currentSet: WatchSet { session.set(at: position) }
    private var step: WatchStep { session.step(at: position) }
    private var exercise: WatchExercise { session.exercises[position.exercise] }
    private var isTimed: Bool { currentSet.kind == .timed }

    /// Start on the weight when a loaded exercise has none yet; otherwise on what changes most.
    private var initialField: Field {
        if !exercise.isBodyweight && !isTimed && weight == 0 { return .weight }
        return isTimed ? .seconds : .reps
    }

    /// Applies crown detents to the selected value. The crown itself counts detents at a fixed
    /// stride because it keeps the stride and range it was created with.
    private func turnCrown(by detents: Double) {
        switch field {
        case .weight: weight = min(max(weight + detents * exercise.weightStep, 0), 2_000)
        case .reps: reps = min(max(reps + detents, 0), 100)
        case .seconds: seconds = min(max(seconds + detents * 5, 0), 3_600)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text([currentSet.label, step.label].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(currentSet.kind == .warmup ? .secondary : .primary)
                Spacer()
                Text("Target \(WatchFormat.target(of: step, in: exercise, unit: session.weightUnit))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ValueTile(
                    value: isTimed && weight == 0 ? "0" : WatchFormat.load(weight, isBodyweight: exercise.isBodyweight),
                    title: isTimed ? "+\(session.weightUnit)" : session.weightUnit,
                    isSelected: field == .weight
                )
                .onTapGesture { field = .weight }
                .accessibilityLabel("Weight")
                .accessibilityValue(weight > 0 ? "\(WatchFormat.weight(weight)) \(session.weightUnit)" : (exercise.isBodyweight ? "Bodyweight" : "Not set"))
                .accessibilityAdjustableAction { direction in
                    weight = max(0, weight + (direction == .increment ? exercise.weightStep : -exercise.weightStep))
                }
                .accessibilityIdentifier("watch_weight")

                if isTimed {
                    ValueTile(value: "\(Int(seconds))", title: "sec", isSelected: field == .seconds)
                        .onTapGesture { field = .seconds }
                        .accessibilityLabel("Seconds")
                        .accessibilityValue("\(Int(seconds))")
                        .accessibilityAdjustableAction { direction in
                            seconds = max(0, seconds + (direction == .increment ? 5 : -5))
                        }
                        .accessibilityIdentifier("watch_seconds")
                } else {
                    ValueTile(value: "\(Int(reps))", title: "reps", isSelected: field == .reps)
                        .onTapGesture { field = .reps }
                        .accessibilityLabel("Reps")
                        .accessibilityValue("\(Int(reps))")
                        .accessibilityAdjustableAction { direction in
                            reps = max(0, reps + (direction == .increment ? 1 : -1))
                        }
                        .accessibilityIdentifier("watch_reps")
                }
            }
            .focusable()
            .focused($crownFocused)
            .digitalCrownRotation(detent: $crownDetents, from: -100_000, through: 100_000, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crownDetents) { old, new in turnCrown(by: new - old) }

            Button {
                onLog(
                    weight > 0 ? weight : nil,
                    isTimed ? nil : Int(reps.rounded()),
                    isTimed ? Int(seconds.rounded()) : nil
                )
            } label: {
                Label(step.isLogged ? "Update" : "Log Set", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .tint(.green)
            .accessibilityIdentifier("watch_log_set")
        }
        .onAppear {
            let entry = step.isLogged
                ? (weight: step.weight, reps: step.reps, seconds: step.seconds)
                : session.suggestedEntry(at: position)
            weight = entry.weight ?? 0
            reps = Double(entry.reps ?? 0)
            seconds = Double(entry.seconds ?? 0)
            field = initialField
            crownFocused = true
        }
    }
}

private struct ValueTile: View {
    let value: String
    let title: String
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(.title2, design: .rounded).monospacedDigit())
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Progress

private struct SetList: View {
    let exercise: WatchExercise
    let unit: String
    let highlighted: WatchStepPosition?
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(spacing: 4) {
            ForEach(exercise.sets.indices, id: \.self) { index in
                let set = exercise.sets[index]
                Button {
                    onSelect(index)
                } label: {
                    HStack {
                        Image(systemName: set.isLogged ? "checkmark.circle.fill" : (highlighted?.set == index ? "circle.inset.filled" : "circle"))
                            .foregroundStyle(set.isLogged ? .green : .secondary)
                        Text(set.label)
                            .font(.caption2)
                            .lineLimit(1)
                        Spacer()
                        Text(summary(set))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(set.isLogged ? "Double tap to change" : "Double tap to log this set next")
            }
        }
        .padding(.top, 4)
    }

    private func summary(_ set: WatchSet) -> String {
        guard let first = set.steps.first else { return "" }
        if set.steps.count > 1 {
            let logged = set.steps.filter(\.isLogged)
            return logged.isEmpty
                ? WatchFormat.target(of: first, in: exercise, unit: unit)
                : logged.map { "\($0.reps ?? 0)" }.joined(separator: "+") + " reps"
        }
        return first.isLogged ? WatchFormat.logged(first, in: exercise, unit: unit) : WatchFormat.target(of: first, in: exercise, unit: unit)
    }
}

private struct ExerciseComplete: View {
    let next: WatchExercise?
    let onNext: () -> Void
    let onFinish: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Label("Exercise done", systemImage: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(.green)
            if let next {
                Button(action: onNext) {
                    VStack(spacing: 0) {
                        Text("Next")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(next.name)
                            .font(.footnote)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("watch_next_exercise")
            } else {
                Button(action: onFinish) {
                    Label("Finish Workout", systemImage: "flag.checkered")
                        .frame(maxWidth: .infinity)
                }
                .tint(.accentColor)
                .accessibilityIdentifier("watch_finish_workout")
            }
        }
        .frame(maxWidth: .infinity)
    }
}
