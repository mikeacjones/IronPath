import SwiftUI

// MARK: - Kettlebell Configuration View

/// Edits the active Gym Profile's kettlebell weights, in the profile's own unit.
/// Each edit is saved as it is made.
struct KettlebellConfigurationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settings = GymSettings.shared

    @State private var editor: KettlebellListEditor
    @State private var newWeightText = ""
    @State private var rejection: KettlebellListEditor.Rejection?

    init() {
        let settings = GymSettings.shared
        _editor = State(initialValue: KettlebellListEditor(
            configured: settings.availableKettlebells,
            unit: settings.preferredWeightUnit
        ))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(editor.weights, id: \.self) { weight in
                        Text(WeightConverter.format(weight, unit: editor.unit))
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
                        TextField(editor.unit.abbreviation, text: $newWeightText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("kettlebell_add_field")

                        Button {
                            add()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)
                        .disabled(newWeightText.trimmingCharacters(in: .whitespaces).isEmpty)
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
        // Text that is not a number is refused the same way as a weight of zero.
        rejection = editor.add(WeightConverter.parse(newWeightText))
        if rejection == nil {
            newWeightText = ""
            save()
        }
    }

    private func save() {
        settings.availableKettlebells = editor.profileValue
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
