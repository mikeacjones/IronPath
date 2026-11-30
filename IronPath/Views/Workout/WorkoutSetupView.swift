import SwiftUI

// MARK: - Quick Workout Sheet

/// One-off workout outside the plan: pick a focus and a time budget.
struct QuickWorkoutSheet: View {
    @Environment(AppState.self) var appState
    @Environment(\.dismiss) var dismiss
    let onCreate: (SessionFocus, Int, Bool) -> Void

    @State private var focus: SessionFocus = .fullBody
    @State private var minutes: Int = 45
    @State private var isDeload = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Focus") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(SessionFocus.quickOptions, id: \.name) { option in
                            FocusCard(focus: option, isSelected: option == focus) {
                                focus = option
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }

                Section {
                    Stepper(value: $minutes, in: 20...120, step: 5) {
                        HStack {
                            Text("Time Available")
                            Spacer()
                            Text("\(minutes) min")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("quick_workout_duration")
                } footer: {
                    Text("Sets are sized to fit, about 2½ minutes per working set including rest.")
                }

                Section {
                    Toggle(isOn: $isDeload) {
                        Label("Deload", systemImage: "arrow.down.heart")
                    }
                } footer: {
                    Text("Deload workouts use about half the sets and lighter loads, and are excluded from progression and PRs.")
                }
            }
            .navigationTitle("Quick Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(focus, minutes, isDeload)
                        dismiss()
                    }
                    .accessibilityIdentifier("create_quick_workout_button")
                }
            }
            .onAppear {
                minutes = appState.userProfile?.workoutPreferences.preferredWorkoutDuration ?? 45
            }
        }
    }
}

private struct FocusCard: View {
    let focus: SessionFocus
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 8) {
                Image(systemName: focus.icon)
                    .font(.title2)
                Text(focus.name)
                    .font(.caption)
                    .fontWeight(.medium)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(isSelected ? Color.blue.opacity(0.2) : Color.cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
