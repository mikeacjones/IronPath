import SwiftUI

/// Today's planned session, or why there isn't one.
struct HomeView: View {
    @Environment(WatchWorkoutStore.self) private var store

    var body: some View {
        NavigationStack {
            ScrollView {
                if let session = store.plannedSession {
                    SessionPreview(session: session) { store.start() }
                } else {
                    StatusMessage(status: store.context?.status, isWaitingForPhone: store.isWaitingForPhone)
                }
            }
            .navigationTitle("IronPath")
        }
    }
}

private struct SessionPreview: View {
    let session: WatchSession
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Today")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(session.name)
                .font(.headline)
            if let subtitle = session.subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Button(action: onStart) {
                Label("Start", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(.accentColor)
            .padding(.vertical, 4)
            .accessibilityIdentifier("watch_start_workout")

            Text("\(session.exercises.count) exercises · \(session.totalSetCount) sets")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(session.exercises) { exercise in
                VStack(alignment: .leading, spacing: 1) {
                    Text(exercise.name)
                        .font(.footnote)
                    Text(exercise.target)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StatusMessage: View {
    let status: WatchContext.Status?
    let isWaitingForPhone: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var symbol: String {
        if isWaitingForPhone { return "checkmark.circle.fill" }
        switch status {
        case .mesocycleComplete: return "flag.checkered"
        case .workoutOnPhone: return "iphone"
        default: return "calendar.badge.plus"
        }
    }

    private var message: String {
        if isWaitingForPhone { return "Workout saved. Your next session will appear once your iPhone syncs." }
        switch status {
        case .noPlan: return "Create a training plan in IronPath on your iPhone to see today's session here."
        case .mesocycleComplete: return "Mesocycle complete. Start the next one in IronPath on your iPhone."
        case .workoutOnPhone: return "A workout is in progress on your iPhone."
        case .ready, nil: return "Open IronPath on your iPhone to sync today's session."
        }
    }
}
