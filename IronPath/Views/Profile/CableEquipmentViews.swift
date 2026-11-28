import SwiftUI

// MARK: - Free Weights Editor

/// Editor for free weights on a cable machine with count support
/// Allows adding multiple of the same weight (e.g., 3x 5lb plates)
struct FreeWeightsEditor: View {
    @Environment(\.equipmentLoad) private var load
    @Binding var freeWeights: [CableMachineConfig.FreeWeight]
    @State private var newWeight: Double?
    @State private var newCount: Int = 1

    /// Common free weight values for quick add
    private var commonWeights: [Double] {
        load.unit == .kilograms ? [1.25, 2.5, 5.0] : [2.5, 5.0, 7.5, 10.0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Current free weights display
            if freeWeights.isEmpty {
                Text("No free weights configured")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach($freeWeights) { $freeWeight in
                        HStack {
                            // Weight display
                            WeightText(freeWeight.weight)
                                .font(.subheadline)
                                .fontWeight(.medium)

                            Spacer()

                            // Count stepper
                            HStack(spacing: 8) {
                                Button {
                                    if freeWeight.count > 1 {
                                        freeWeight.count -= 1
                                    }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(freeWeight.count > 1 ? .blue : .gray)
                                }
                                .buttonStyle(.plain)
                                .disabled(freeWeight.count <= 1)

                                Text("\(freeWeight.count)")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .frame(minWidth: 24)

                                Button {
                                    freeWeight.count += 1
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundStyle(.blue)
                                }
                                .buttonStyle(.plain)
                            }

                            // Delete button
                            Button {
                                withAnimation {
                                    freeWeights.removeAll { $0.id == freeWeight.id }
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.orange.opacity(0.1))
                        .cornerRadius(8)
                    }
                }
            }

            Divider()

            // Quick add buttons for common weights
            Text("Quick Add")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(commonWeights.filter { weight in
                        !freeWeights.contains { $0.weight == weight }
                    }, id: \.self) { weight in
                        Button {
                            withAnimation {
                                freeWeights.append(CableMachineConfig.FreeWeight(weight: weight, count: 1))
                            }
                        } label: {
                            WeightText(weight)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color(.secondarySystemBackground))
                                .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Custom weight entry
            HStack {
                WeightField($newWeight)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)

                Text(load.unit.abbreviation)
                    .foregroundStyle(.secondary)

                Text("×")
                    .foregroundStyle(.secondary)

                Stepper("\(newCount)", value: $newCount, in: 1...10)
                    .labelsHidden()
                    .frame(width: 94)

                Text("\(newCount)")
                    .frame(width: 20)

                Button("Add") {
                    if let weight = newWeight, weight > 0 {
                        // Check if this weight already exists
                        if let existingIndex = freeWeights.firstIndex(where: { $0.weight == weight }) {
                            // Add to existing count
                            freeWeights[existingIndex].count += newCount
                        } else {
                            // Add new free weight
                            withAnimation {
                                freeWeights.append(CableMachineConfig.FreeWeight(weight: weight, count: newCount))
                            }
                        }
                        newWeight = nil
                        newCount = 1
                    }
                }
                .disabled((newWeight ?? 0) <= 0)
            }
        }
    }
}

// MARK: - Cable Machine Config Editor

struct CableMachineConfigEditor: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.equipmentLoad) private var load
    @State var config: CableMachineConfig
    let title: String
    let onSave: (CableMachineConfig) -> Void

    private var weightUnit: WeightUnit {
        load.unit
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($config.plateTiers) { $tier in
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Tier \(config.plateTiers.firstIndex(where: { $0.id == tier.id })! + 1)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                TierInputRow(tier: $tier)
                            }

                            Spacer()

                            Button(role: .destructive) {
                                config.plateTiers.removeAll { $0.id == tier.id }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                            .disabled(config.plateTiers.count <= 1)
                        }
                    }

                    Button {
                        config.plateTiers.append(CableMachineConfig.PlateTier(plateWeight: 10.0, plateCount: 10))
                    } label: {
                        Label("Add Plate Tier", systemImage: "plus.circle")
                    }
                } header: {
                    Text("Plate Stack")
                } footer: {
                    let example = weightUnit == .kilograms ? "6×4kg then 12×5kg" : "6×9lb then 12×12.5lb"
                    Text("Define your machine's weight stack. Add multiple tiers if plates have different weights (e.g., \(example))")
                }

                Section {
                    FreeWeightsEditor(freeWeights: $config.freeWeights)
                } header: {
                    Text("Free Weights")
                } footer: {
                    if config.freeWeights.isEmpty {
                        Text("Add-on weights that can be attached to the cable (e.g., 2.5\(weightUnit.abbreviation) or 5\(weightUnit.abbreviation) plates). These are optional when selecting a weight.")
                    } else {
                        let totalFreeWeights = config.freeWeights.reduce(0) { $0 + $1.count }
                        Text("This machine has \(totalFreeWeights) free weight plate(s) available.")
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Preview: \(config.stackDescription(unit: weightUnit, formatWeight: { load.text($0, showingUnit: false) }))")
                            .font(.subheadline)
                            .fontWeight(.medium)

                        Text("Available weights:")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        let weights = config.availableWeights
                        let preview = weights.prefix(15).map { load.text($0, showingUnit: false) }.joined(separator: ", ")
                        Text(preview + (weights.count > 15 ? "... (\(weights.count) total)" : ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text("Max: \(load.text(weights.last ?? 0))")
                            .font(.caption)
                            .foregroundStyle(.blue)
                    }
                } header: {
                    Text("Preview")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        // Resign first responder to commit any active text field values
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        // Small delay to ensure commit handlers run
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            onSave(config)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Tier Input Row

/// Helper view for tier input that allows clearing fields
/// Uses string-based editing and converts to numbers on blur/submit
struct TierInputRow: View {
    @Binding var tier: CableMachineConfig.PlateTier

    private let gymSettings: GymSettingsProviding

    @Environment(\.equipmentLoad) private var load
    @State private var countText: String = ""
    @FocusState private var countFocused: Bool

    /// A cleared or non-positive weight is not written to the tier; the field shows the
    /// tier's weight again when it loses focus.
    private var plateWeight: Binding<Double?> {
        Binding(
            get: { tier.plateWeight },
            set: { newValue in
                if let newValue, newValue > 0 { tier.plateWeight = newValue }
            }
        )
    }

    init(tier: Binding<CableMachineConfig.PlateTier>, gymSettings: GymSettingsProviding? = nil) {
        self._tier = tier
        self.gymSettings = gymSettings ?? GymSettings.shared
    }

    var body: some View {
        HStack {
            TextField("Count", text: $countText)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 60)
                .focused($countFocused)
                .onChange(of: countFocused) { _, focused in
                    if !focused {
                        commitCount()
                    }
                }
                .onSubmit { commitCount() }
            Text("×")
            WeightField(plateWeight)
                .textFieldStyle(.roundedBorder)
                .frame(width: 70)
            Text(load.unit.abbreviation)
                .foregroundStyle(.secondary)
        }
        .onAppear {
            countText = String(tier.plateCount)
        }
        .onChange(of: tier.plateCount) { _, newValue in
            if !countFocused {
                countText = String(newValue)
            }
        }
    }

    private func commitCount() {
        if let value = Int(countText), value > 0 {
            tier.plateCount = value
        } else if countText.isEmpty {
            // Keep minimum of 1 if cleared
            tier.plateCount = 1
            countText = "1"
        } else {
            // Reset to current value if invalid
            countText = String(tier.plateCount)
        }
    }
}
