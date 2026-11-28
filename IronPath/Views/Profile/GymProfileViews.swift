import SwiftUI

// MARK: - Gym Profile Row

struct GymProfileRow: View {
    let profile: GymProfile
    let isActive: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack {
            Button {
                onSelect()
            } label: {
                HStack {
                    Image(systemName: profile.icon)
                        .font(.title2)
                        .foregroundStyle(isActive ? .blue : .secondary)
                        .frame(width: 32)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name)
                            .fontWeight(isActive ? .semibold : .regular)
                        Text("\(profile.availableEquipment.count) equipment types")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.blue)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                onEdit()
            } label: {
                Image(systemName: "pencil.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Gym Profile Editor

struct GymProfileEditorView: View {
    let profile: GymProfile?
    let equipmentManager: EquipmentManaging
    let onSave: (GymProfile) -> Void
    var onDelete: (() -> Void)?

    @Environment(\.dismiss) var dismiss
    @State private var name: String = ""
    @State private var selectedIcon: String = "dumbbell.fill"
    @State private var preferredWeightUnit: WeightUnit = .pounds
    @State private var selectedEquipment: Set<Equipment> = Set(Equipment.allCases)
    @State private var selectedMachines: Set<SpecificMachine> = Set(SpecificMachine.allCases)
    @State private var dumbbellMaxWeight: Double = 120.0
    @State private var showingDeleteConfirmation = false
    @State private var showingMachineSelection = false
    @State private var showUnitChangeWarning = false

    private let icons = [
        "dumbbell.fill",
        "building.2.fill",
        "house.fill",
        "figure.strengthtraining.traditional",
        "building.columns.fill",
        "briefcase.fill"
    ]

    private var isEditing: Bool {
        profile != nil
    }

    /// Weights on this screen are in the unit being picked, not the active workout's
    private var load: EquipmentLoad {
        EquipmentLoad(profile: profile ?? .defaultProfile, unit: preferredWeightUnit)
    }

    var body: some View {
        editor
            .equipmentLoad(editing: profile, unit: preferredWeightUnit)
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section("Profile Info") {
                    TextField("Profile Name", text: $name)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 50))], spacing: 12) {
                        ForEach(icons, id: \.self) { icon in
                            Button {
                                selectedIcon = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title2)
                                    .frame(width: 44, height: 44)
                                    .background(selectedIcon == icon ? Color.blue.opacity(0.2) : Color.clear)
                                    .cornerRadius(8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(selectedIcon == icon ? Color.blue : Color.clear, lineWidth: 2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 8)
                }

                Section {
                    Picker("Weight Unit", selection: $preferredWeightUnit) {
                        Text("Pounds (lbs)").tag(WeightUnit.pounds)
                        Text("Kilograms (kg)").tag(WeightUnit.kilograms)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Weight Unit")
                } footer: {
                    Text("All new workouts will use this unit. Historical workouts display in their original unit.")
                }

                Section {
                    // Use reusable equipment selection (includes custom equipment for gym profiles)
                    EquipmentSelectionList(
                        selectedEquipment: $selectedEquipment,
                        includeCustomEquipment: true,
                        equipmentManager: equipmentManager
                    )
                } header: {
                    Text("Available Equipment")
                } footer: {
                    Text("Select all equipment available at this gym")
                }

                Section {
                    Button {
                        showingMachineSelection = true
                    } label: {
                        HStack {
                            Text("Other Machines")
                            Spacer()
                            Text("\(selectedMachines.count) selected")
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                } header: {
                    Text("Other Machines")
                } footer: {
                    Text("Select specific gym machines available (pec deck, hack squat, etc.)")
                }

                Section("Quick Settings") {
                    Stepper(
                        "Max Dumbbell: \(load.text(dumbbellMaxWeight))",
                        value: $dumbbellMaxWeight,
                        in: GymProfile.dumbbellMaxWeightRange(for: preferredWeightUnit),
                        step: GymProfile.dumbbellMaxWeightStep(for: preferredWeightUnit)
                    )
                }

                if isEditing && onDelete != nil {
                    Section {
                        Button("Delete Profile", role: .destructive) {
                            showingDeleteConfirmation = true
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Gym Profile" : "New Gym Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveProfile()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let profile = profile {
                    name = profile.name
                    selectedIcon = profile.icon
                    preferredWeightUnit = profile.preferredWeightUnit
                    selectedEquipment = profile.availableEquipment
                    selectedMachines = profile.availableMachines
                    dumbbellMaxWeight = profile.dumbbellMaxWeight
                }
            }
            .onChange(of: preferredWeightUnit) { oldUnit, newUnit in
                var scratch = GymProfile.defaultProfile
                scratch.preferredWeightUnit = oldUnit
                scratch.dumbbellMaxWeight = dumbbellMaxWeight
                EquipmentLoad.convertEquipment(in: &scratch, to: newUnit)
                dumbbellMaxWeight = scratch.dumbbellMaxWeight
            }
            .sheet(isPresented: $showingMachineSelection) {
                // Use reusable machine selection (includes custom machines for gym profiles)
                MachineSelectionSheet(
                    selectedMachines: $selectedMachines,
                    includeCustomMachines: true,
                    equipmentManager: equipmentManager
                )
            }
            .alert("Delete Profile?", isPresented: $showingDeleteConfirmation) {
                Button("Delete", role: .destructive) {
                    onDelete?()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete this gym profile and its settings.")
            }
        }
    }

    private func saveProfile() {
        let originalUnit = profile?.preferredWeightUnit ?? preferredWeightUnit
        var updatedProfile = profile ?? GymProfile(
            name: name,
            icon: selectedIcon,
            availableEquipment: selectedEquipment,
            preferredWeightUnit: preferredWeightUnit,
            availableMachines: selectedMachines,
            defaultCableConfig: .defaultConfigForUnit(preferredWeightUnit),
            dumbbellIncrement: GymProfile.defaultDumbbellIncrement(for: preferredWeightUnit),
            dumbbellMinWeight: GymProfile.defaultDumbbellMinWeight(for: preferredWeightUnit),
            dumbbellMaxWeight: GymProfile.defaultDumbbellMaxWeight(for: preferredWeightUnit),
            defaultAvailablePlates: GymSettings.standardPlatesForUnit(preferredWeightUnit),
            selectedBarWeight: GymProfile.defaultBarWeight(for: preferredWeightUnit)
        )

        if originalUnit != preferredWeightUnit {
            EquipmentLoad.convertEquipment(in: &updatedProfile, to: preferredWeightUnit)
        }

        updatedProfile.name = name
        updatedProfile.icon = selectedIcon
        updatedProfile.preferredWeightUnit = preferredWeightUnit
        updatedProfile.availableEquipment = selectedEquipment
        updatedProfile.availableMachines = selectedMachines
        updatedProfile.dumbbellMaxWeight = dumbbellMaxWeight

        onSave(updatedProfile)
        dismiss()
    }
}

// Note: GymMachineSelectionView has been replaced by the reusable MachineSelectionSheet
// in EquipmentSelectionComponents.swift
