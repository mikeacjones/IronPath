import SwiftUI

/// View for adding new custom equipment. Exercises are linked afterwards from the edit screen.
struct AddCustomEquipmentView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(DependencyContainer.self) private var dependencies
    @State private var equipmentManager = EquipmentManager.shared

    @State private var equipmentName = ""
    @State private var selectedType: CustomEquipment.CustomEquipmentType = .equipmentCategory
    @State private var selectedWeightConfig: CustomEquipment.WeightConfiguration = .plateLoaded
    @State private var selectedIcon = "dumbbell"

    @State private var errorMessage: String?

    private var trimmedName: String {
        equipmentName.trimmingCharacters(in: .whitespaces)
    }

    private var isDuplicate: Bool {
        guard !trimmedName.isEmpty else { return false }
        return equipmentManager.equipmentExists(name: trimmedName)
    }

    var body: some View {
        NavigationStack {
            Form {
                // Equipment Details Section
                Section {
                    TextField("Equipment Name", text: $equipmentName)
                        .autocorrectionDisabled()

                    if isDuplicate {
                        Label("Equipment with this name already exists", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.caption)
                    }

                    Picker("Type", selection: $selectedType) {
                        Text("Equipment Category").tag(CustomEquipment.CustomEquipmentType.equipmentCategory)
                        Text("Specific Machine").tag(CustomEquipment.CustomEquipmentType.specificMachine)
                    }
                } header: {
                    Text("Equipment Details")
                } footer: {
                    Text(selectedType == .equipmentCategory
                        ? "Equipment categories are general types like barbells or dumbbells"
                        : "Specific machines are unique equipment like a particular cable attachment or specialty rack")
                }

                // Weight Configuration Section
                Section {
                    ForEach(CustomEquipment.WeightConfiguration.allCases, id: \.self) { config in
                        Button {
                            selectedWeightConfig = config
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: config.iconName)
                                    .font(.title3)
                                    .foregroundStyle(selectedWeightConfig == config ? .blue : .secondary)
                                    .frame(width: 30)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(config.displayName)
                                        .font(.subheadline)
                                        .fontWeight(selectedWeightConfig == config ? .semibold : .regular)
                                        .foregroundStyle(.primary)
                                    Text(config.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }

                                Spacer()

                                if selectedWeightConfig == config {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.blue)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Weight Configuration")
                } footer: {
                    Text("How weight is added or selected for this equipment")
                }

                // Icon Selection Section
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 50))], spacing: 8) {
                        ForEach(EquipmentManager.availableIcons, id: \.self) { icon in
                            Button {
                                selectedIcon = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title2)
                                    .frame(width: 44, height: 44)
                                    .background(selectedIcon == icon ? Color.blue.opacity(0.2) : Color.clear)
                                    .clipShape(.rect(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Icon")
                }

                // Preview Section
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: selectedIcon)
                            .font(.title)
                            .foregroundStyle(.purple)
                            .frame(width: 50)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(trimmedName.isEmpty ? "Equipment Name" : trimmedName)
                                .font(.headline)
                                .foregroundStyle(trimmedName.isEmpty ? .secondary : .primary)

                            HStack(spacing: 8) {
                                Text(selectedType.displayName)
                                Text("•")
                                Image(systemName: selectedWeightConfig.iconName)
                                Text(selectedWeightConfig.displayName)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Preview")
                }

                // Error Section
                if let error = errorMessage {
                    Section {
                        Label(error, systemImage: "xmark.circle")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        save()
                    } label: {
                        Text("Save Equipment")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(trimmedName.isEmpty || isDuplicate)
                } footer: {
                    Text("After saving, open the equipment to add exercises that use it. Plans can then pick those exercises when this equipment is in your gym.")
                }
            }
            .navigationTitle("Add Equipment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        let equipment = CustomEquipment(
            id: UUID(),
            name: CustomEquipment.normalizeName(trimmedName),
            displayName: trimmedName,
            icon: selectedIcon,
            equipmentType: selectedType,
            weightConfiguration: selectedWeightConfig,
            createdAt: Date(),
            updatedAt: Date()
        )

        do {
            try dependencies.customEquipmentStore.addEquipment(equipment)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    AddCustomEquipmentView()
}
