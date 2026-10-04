import SwiftUI

/// The workout in progress: live metrics, the exercise list, and finishing.
struct WorkoutView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @State private var path: [Int] = []
    @State private var confirmFinish = false

    var body: some View {
        NavigationStack(path: $path) {
            if let session = store.session {
                List {
                    Section {
                        MetricsRow(startedAt: session.startedAt ?? Date())
                    }
                    Section {
                        ForEach(session.exercises.indices, id: \.self) { index in
                            NavigationLink(value: index) {
                                ExerciseRow(exercise: session.exercises[index])
                            }
                        }
                    }
                    Section {
                        Button(role: .destructive) {
                            confirmFinish = true
                        } label: {
                            Label("End Workout", systemImage: "stop.fill")
                        }
                        .accessibilityIdentifier("watch_end_workout")
                    }
                }
                .navigationTitle("Workout")
                .navigationDestination(for: Int.self) { index in
                    ExerciseView(
                        exerciseIndex: index,
                        onNextExercise: { path = [$0] },
                        onFinish: {
                            path = []
                            confirmFinish = true
                        }
                    )
                }
                .confirmationDialog(finishTitle(session), isPresented: $confirmFinish, titleVisibility: .visible) {
                    if session.hasLoggedWork {
                        Button("Save Workout") { Task { await store.finish(save: true) } }
                    }
                    Button("Discard Workout", role: .destructive) { Task { await store.finish(save: false) } }
                    Button("Keep Going", role: .cancel) {}
                }
            }
        }
        .onAppear {
            if path.isEmpty, let next = store.session?.nextPosition() {
                path = [next.exercise]
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { store.isResting },
            set: { if !$0 { store.skipRest() } }
        )) {
            RestView()
        }
    }

    private func finishTitle(_ session: WatchSession) -> String {
        guard session.hasLoggedWork else { return "Nothing logged yet" }
        let remaining = session.totalSetCount - session.loggedSetCount
        return remaining == 0 ? "Finish workout?" : "\(remaining) sets not logged. They won't be saved."
    }
}

private struct MetricsRow: View {
    @Environment(WatchWorkoutStore.self) private var store
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 1)) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(WatchFormat.duration(context.date.timeIntervalSince(startedAt)))
                    .font(.system(.title3, design: .rounded).monospacedDigit())
                    .foregroundStyle(.yellow)
                HStack(spacing: 10) {
                    Label(store.tracker.heartRate.map { "\(Int($0))" } ?? "--", systemImage: "heart.fill")
                        .foregroundStyle(.red)
                    Label("\(Int(store.tracker.activeCalories)) kcal", systemImage: "flame.fill")
                        .foregroundStyle(.orange)
                }
                .font(.footnote.monospacedDigit())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary(elapsed: context.date.timeIntervalSince(startedAt)))
        }
        .accessibilityIdentifier("watch_metrics")
    }

    private func accessibilitySummary(elapsed: TimeInterval) -> String {
        let time = Duration.seconds(Int(elapsed)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        let heart = store.tracker.heartRate.map { "heart rate \(Int($0))" } ?? "heart rate unavailable"
        return "\(time) elapsed, \(heart), \(Int(store.tracker.activeCalories)) calories"
    }
}

private struct ExerciseRow: View {
    let exercise: WatchExercise

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name)
                    .font(.footnote)
                    .lineLimit(2)
                Text("\(exercise.loggedSetCount)/\(exercise.sets.count) sets")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if exercise.isFinished {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Done")
            }
        }
    }
}
