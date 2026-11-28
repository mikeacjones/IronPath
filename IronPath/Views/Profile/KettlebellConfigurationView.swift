import SwiftUI

// MARK: - Kettlebell Configuration View

/// Edits the active Gym Profile's kettlebell weights. Each edit is saved as it is made.
struct KettlebellConfigurationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(GymProfiles.self) private var gymProfiles

    @State private var editor: KettlebellListEditor
    @State private var newWeight: Double?
    @State private var rejection: KettlebellListEditor.Rejection?

    init(profile: GymProfile) {
        _editor = State(initialValue: KettlebellListEditor(
            configured: profile.availableKettlebells,
            unit: profile.preferredWeightUnit
        ))
    }

    var body: some View {
        content
            // Weights here are in the profile's unit, not the active workout's.
            .equipmentLoad(editing: gymProfiles.active, unit: editor.unit)
    }

    private var content: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(editor.weights, id: \.self) { weight in
                        WeightText(weight)
                    }
                    .onDelete { indexSet in
                        for weight in indexSet.map({ editor.weights[$0] }) {
                            editor.remove(weight)
                        }
                        save()
                    }
                } header: {
                    Text("Kettlebells")
                } footer: {
                    Text("Swipe left to remove a kettlebell. Removing them all restores the standard set.")
                }

                Section {
                    HStack {
                        WeightField($newWeight, placeholder: editor.unit.abbreviation)
                            .accessibilityIdentifier("kettlebell_add_field")

                        Button {
                            add()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)
                        .disabled(newWeight == nil)
                        .accessibilityIdentifier("kettlebell_add_button")
                        .accessibilityLabel("Add kettlebell")
                    }
                } header: {
                    Text("Add Kettlebell")
                } footer: {
                    if let message = rejection.map(Self.message) {
                        Text(message).foregroundStyle(.red)
                    }
                }

                Section {
                    Button("Reset to Standard Set") {
                        editor.resetToStandard()
                        rejection = nil
                        save()
                    }
                }
            }
            .navigationTitle("Kettlebells")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func add() {
        rejection = editor.add(newWeight)
        if rejection == nil {
            newWeight = nil
            save()
        }
    }

    private func save() {
        gymProfiles.active.availableKettlebells = editor.profileValue
    }

    private static func message(for rejection: KettlebellListEditor.Rejection) -> String {
        switch rejection {
        case .notAWeight: "Enter a weight greater than zero."
        case .tooHeavy: "That is heavier than any kettlebell."
        case .duplicate: "That kettlebell is already in the list."
        case .tooMany: "The list is full."
        }
    }
}
