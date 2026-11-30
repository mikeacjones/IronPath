import SwiftUI

/// Countdown between sets. The store plays a haptic and dismisses this when time is up.
struct RestView: View {
    @Environment(WatchWorkoutStore.self) private var store

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = max(store.restEndsAt?.timeIntervalSince(context.date) ?? 0, 0)
            let fraction = store.restDuration > 0 ? remaining / Double(store.restDuration) : 0

            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.15), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("Rest")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(WatchFormat.duration(remaining))
                            .font(.system(.title2, design: .rounded).monospacedDigit())
                            .fontWeight(.semibold)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(12)
                }
                .frame(width: 104, height: 104)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Rest")
                .accessibilityValue("\(Int(remaining.rounded(.up))) seconds left")

                if let upNext {
                    Text("Next: \(upNext)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                HStack {
                    Button("+15s") { store.extendRest(by: 15) }
                        .accessibilityIdentifier("watch_rest_add")
                    Button("Skip") { store.skipRest() }
                        .tint(.accentColor)
                        .accessibilityIdentifier("watch_rest_skip")
                }
            }
        }
    }

    private var upNext: String? {
        guard let session = store.session,
              let position = session.nextPosition(startingAt: store.lastLogged?.exercise ?? 0) else { return nil }
        let step = session.step(at: position)
        let entry = session.suggestedEntry(at: position)
        let load = WatchFormat.entry(weight: entry.weight, reps: entry.reps, seconds: entry.seconds, unit: session.weightUnit, isBodyweight: session.exercises[position.exercise].isBodyweight)
        let name = position.exercise == store.lastLogged?.exercise ? (step.label ?? session.set(at: position).label) : session.exercises[position.exercise].name
        return "\(name) · \(load)"
    }
}
