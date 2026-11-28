import SwiftUI

// MARK: - Gym Equipment Settings View

struct GymEquipmentSettingsView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.equipmentLoad) private var load
    @Environment(GymProfiles.self) private var gymProfiles
    @State private var showingDefaultCableEditor = false
    @State private var showingDumbbellConfig = false
    @State private var showingKettlebellConfig = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showingDefaultCableEditor = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Default Cable Machine")
                                    .foregroundStyle(.primary)
                                Text(gymProfiles.active.defaultCableConfig.stackDescription(unit: load.unit, formatWeight: { load.text($0, showingUnit: false) }))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !gymProfiles.active.cableMachineConfigs.isEmpty {
                        ForEach(Array(gymProfiles.active.cableMachineConfigs.keys.sorted()), id: \.self) { exercise in
                            if let config = gymProfiles.active.cableMachineConfigs[exercise] {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(exercise)
                                        Text(config.stackDescription(unit: load.unit, formatWeight: { load.text($0, showingUnit: false) }))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("Custom")
                                        .font(.caption)
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                        .onDelete { indexSet in
                            var profile = gymProfiles.active
                            let keys = Array(profile.cableMachineConfigs.keys.sorted())
                            for index in indexSet {
                                profile.cableMachineConfigs.removeValue(forKey: keys[index])
                            }
                            gymProfiles.active = profile
                        }
                    }
                } header: {
                    Label("Cable Machines", systemImage: "cable.connector")
                } footer: {
                    Text("Configure plate stacks and free weights for your cable machines. Custom configs can be set per-exercise when logging sets.")
                }

                Section {
                    Button {
                        showingDumbbellConfig = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Configure Dumbbells")
                                    .foregroundStyle(.primary)
                                Text(dumbbellSummary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Label("Dumbbells", systemImage: "dumbbell")
                } footer: {
                    Text("Configure the dumbbell weights available at your gym. You can select specific weights or use a range.")
                }

                if gymProfiles.active.availableEquipment.contains(.kettlebells) {
                    Section {
                        Button {
                            showingKettlebellConfig = true
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("Configure Kettlebells")
                                        .foregroundStyle(.primary)
                                    Text(kettlebellSummary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("kettlebell_settings_link")
                    } header: {
                        Label("Kettlebells", systemImage: "figure.strengthtraining.functional")
                    } footer: {
                        Text("Configure the kettlebell weights available at your gym. Without a list, a standard set is used.")
                    }
                }

                Section {
                    Text("These settings are sent to your AI when generating workouts to ensure only achievable weights are suggested.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Gym Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingDefaultCableEditor) {
                CableMachineConfigEditor(
                    config: gymProfiles.active.defaultCableConfig,
                    title: "Default Cable Machine",
                    onSave: { newConfig in
                        gymProfiles.active.defaultCableConfig = newConfig
                    }
                )
            }
            .sheet(isPresented: $showingDumbbellConfig) {
                DumbbellConfigurationView(profile: gymProfiles.active)
            }
            .sheet(isPresented: $showingKettlebellConfig) {
                KettlebellConfigurationView(profile: gymProfiles.active)
            }
        }
    }

    private var kettlebellSummary: String {
        let profile = gymProfiles.active
        let weights = KettlebellListEditor(configured: profile.availableKettlebells, unit: profile.preferredWeightUnit).weights
        let text = weights.map { load.text($0, showingUnit: false) }.joined(separator: ", ")
        let prefix = profile.availableKettlebells?.isEmpty == false ? "" : "Standard: "
        return "\(prefix)\(text) \(load.unit.abbreviation)"
    }

    private var dumbbellSummary: String {
        if let dumbbells = gymProfiles.active.availableDumbbells {
            let sorted = dumbbells.sorted()
            if sorted.count <= 5 {
                return sorted.map { load.text($0, showingUnit: false) }.joined(separator: ", ") + " \(load.unit.abbreviation)"
            } else {
                return "\(sorted.count) weights: \(load.text(sorted.first ?? 0, showingUnit: false))-\(load.text(sorted.last ?? 0)))"
            }
        } else {
            return "\(load.text(gymProfiles.active.dumbbellMinWeight, showingUnit: false))-\(load.text(gymProfiles.active.dumbbellMaxWeight)) (\(load.text(gymProfiles.active.dumbbellIncrement)) increments)"
        }
    }
}

// MARK: - Flow Layout

/// A simple flow layout that wraps content to new lines
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = layout(in: proposal.width ?? 0, subviews: subviews)
        return CGSize(width: proposal.width ?? 0, height: result.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(in: bounds.width, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }

    private func layout(in width: CGFloat, subviews: Subviews) -> (height: CGFloat, positions: [CGPoint]) {
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)

            if x + size.width > width && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }

            positions.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }

        return (y + rowHeight, positions)
    }
}
