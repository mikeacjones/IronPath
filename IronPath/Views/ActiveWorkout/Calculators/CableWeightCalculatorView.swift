import SwiftUI

// MARK: - Cable Weight Calculator View

/// Calculator for selecting the correct pin position and weights on a cable machine
struct CableWeightCalculatorView: View {
    let targetWeight: Double
    let exerciseName: String
    let weightUnit: WeightUnit
    let onSelectWeight: (Double) -> Void

    private let gymSettings: GymSettingsProviding

    @Environment(\.dismiss) var dismiss
    @Environment(DependencyContainer.self) private var dependencies
    @State private var showingConfigEditor = false

    init(
        targetWeight: Double,
        exerciseName: String,
        weightUnit: WeightUnit = .pounds,
        onSelectWeight: @escaping (Double) -> Void,
        gymSettings: GymSettingsProviding? = nil
    ) {
        self.targetWeight = targetWeight
        self.exerciseName = exerciseName
        self.weightUnit = weightUnit
        self.onSelectWeight = onSelectWeight
        self.gymSettings = gymSettings ?? GymSettings.shared
    }

    private var config: CableMachineConfig {
        gymSettings.cableConfig(for: exerciseName)
    }

    private var activeProfile: GymProfile {
        dependencies.gymProfileManager.activeProfile ?? .defaultProfile
    }

    /// The stack in the unit this screen shows. The stack itself is stored in the gym's unit.
    private var station: EquipmentLoad.Station {
        EquipmentLoad(profile: activeProfile, unit: weightUnit).on(.cables, exercise: exerciseName)
    }

    private var availableWeights: [Double] {
        station.weights(upTo: 100_000)
    }

    private var nearestWeight: Double {
        station.nearest(to: targetWeight)
    }

    private var weightsNearTarget: [Double] {
        station.nearby(targetWeight, count: 7)
    }

    /// Pin and add-on weight for a loadable weight, in the unit this screen shows.
    private func breakdown(of weight: Double) -> (pin: Int, freeWeight: Double)? {
        guard case let .stack(pin, _, freeWeight)? = station.breakdown(of: weight) else { return nil }
        return (pin, freeWeight)
    }

    private var hasCustomConfig: Bool {
        gymSettings.cableMachineConfigs[exerciseName] != nil
    }

    private var unit: String {
        weightUnit.abbreviation
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Current target
                    VStack(spacing: 4) {
                        Text("Target Weight")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(formatWeight(targetWeight)) \(unit)")
                            .font(.system(size: 48, weight: .bold))
                    }
                    .padding(.top)

                    // Cable machine config info
                    Button {
                        showingConfigEditor = true
                    } label: {
                        VStack(spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(hasCustomConfig ? exerciseName : "Default Cable Machine")
                                            .font(.subheadline)
                                            .fontWeight(.medium)
                                        if hasCustomConfig {
                                            Text("Custom")
                                                .font(.caption2)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.blue)
                                                .foregroundStyle(.white)
                                                .clipShape(.rect(cornerRadius: 6))
                                        }
                                    }
                                    Text(config.stackDescription(unit: activeProfile.preferredWeightUnit))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "pencil.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.blue)
                            }

                            Text("Tap to configure plate stack for this exercise")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(Color.cardFill)
                        .clipShape(.rect(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)

                    Divider()

                    // Available weights grid
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Select Weight")
                            .font(.headline)
                            .padding(.horizontal)

                        LazyVGrid(columns: [
                            GridItem(.flexible()),
                            GridItem(.flexible()),
                            GridItem(.flexible())
                        ], spacing: 10) {
                            ForEach(weightsNearTarget, id: \.self) { weight in
                                let breakdown = breakdown(of: weight)
                                Button {
                                    onSelectWeight(weight)
                                } label: {
                                    CableWeightButton(
                                        weight: weight,
                                        pinNumber: breakdown?.pin,
                                        freeWeight: breakdown?.freeWeight ?? 0,
                                        isSelected: weight == nearestWeight,
                                        weightUnit: weightUnit,
                                        gymSettings: gymSettings
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)

                        // Show more weights option
                        if availableWeights.count > 7 {
                            DisclosureGroup("All available weights (\(availableWeights.count))") {
                                LazyVGrid(columns: [
                                    GridItem(.flexible()),
                                    GridItem(.flexible()),
                                    GridItem(.flexible())
                                ], spacing: 8) {
                                    ForEach(availableWeights, id: \.self) { weight in
                                        let breakdown = breakdown(of: weight)
                                        Button {
                                            onSelectWeight(weight)
                                        } label: {
                                            VStack(spacing: 2) {
                                                Text("\(formatWeight(weight))")
                                                    .font(.caption)
                                                    .fontWeight(.medium)
                                                if let bd = breakdown {
                                                    if bd.pin > 0 && bd.freeWeight > 0 {
                                                        Text("Pin \(bd.pin)+\(formatWeight(bd.freeWeight))")
                                                            .font(.system(size: 9))
                                                            .foregroundStyle(.blue)
                                                    } else if bd.pin > 0 {
                                                        Text("Pin \(bd.pin)")
                                                            .font(.system(size: 9))
                                                            .foregroundStyle(.blue)
                                                    } else if bd.freeWeight > 0 {
                                                        Text("\(formatWeight(bd.freeWeight))\(unit) free")
                                                            .font(.system(size: 9))
                                                            .foregroundStyle(.orange)
                                                    }
                                                }
                                            }
                                            .padding(.vertical, 6)
                                            .frame(maxWidth: .infinity)
                                            .background(Color.cardFill)
                                            .clipShape(.rect(cornerRadius: 8))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    Spacer(minLength: 40)
                }
            }
            .navigationTitle("Cable Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingConfigEditor) {
                CableMachineConfigEditor(
                    config: config,
                    title: exerciseName,
                    onSave: { newConfig in
                        gymSettings.setCableConfig(newConfig, for: exerciseName)
                    }
                )
            }
        }
    }

    private func formatWeight(_ w: Double) -> String {
        WeightConverter.format(w, unit: weightUnit, includeUnit: false)
    }
}

// MARK: - Cable Weight Button

/// Button showing weight with pin location indicator
struct CableWeightButton: View {
    let weight: Double
    let pinNumber: Int?
    let freeWeight: Double
    let isSelected: Bool
    let weightUnit: WeightUnit

    private let gymSettings: GymSettingsProviding

    init(
        weight: Double,
        pinNumber: Int?,
        freeWeight: Double = 0,
        isSelected: Bool,
        weightUnit: WeightUnit = .pounds,
        gymSettings: GymSettingsProviding? = nil
    ) {
        self.weight = weight
        self.pinNumber = pinNumber
        self.freeWeight = freeWeight
        self.isSelected = isSelected
        self.weightUnit = weightUnit
        self.gymSettings = gymSettings ?? GymSettings.shared
    }

    private var unit: String {
        weightUnit.abbreviation
    }

    var body: some View {
        VStack(spacing: 4) {
            Text("\(formatWeight(weight))")
                .font(.title3)
                .fontWeight(.semibold)
            Text(unit)
                .font(.caption2)
                .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)

            // Pin location indicator with free weight info
            if let pin = pinNumber, pin > 0 {
                VStack(spacing: 1) {
                    HStack(spacing: 2) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                        Text("Pin \(pin)")
                            .font(.caption2)
                            .fontWeight(.medium)
                    }
                    if freeWeight > 0 {
                        Text("+ \(formatWeight(freeWeight))\(unit)")
                            .font(.system(size: 9))
                    }
                }
                .foregroundStyle(isSelected ? .white.opacity(0.9) : .blue)
                .padding(.top, 2)
            } else if freeWeight > 0 {
                // Only free weights, no pin
                Text("\(formatWeight(freeWeight))\(unit) free")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : .orange)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(isSelected ? Color.blue : Color.cardFill)
        .foregroundStyle(isSelected ? .white : .primary)
        .clipShape(.rect(cornerRadius: 20))
    }

    private func formatWeight(_ w: Double) -> String {
        WeightConverter.format(w, unit: weightUnit, includeUnit: false)
    }
}

// MARK: - Weight Option Row

/// A row showing a weight option with selection indicator
struct WeightOptionRow: View {
    let weight: Double
    let label: String
    let isSelected: Bool
    let weightUnit: WeightUnit

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("\(formatWeight(weight)) \(weightUnit.abbreviation)")
                    .font(.title2)
                    .fontWeight(.semibold)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.title2)
            } else {
                Image(systemName: "circle")
                    .foregroundStyle(.gray)
                    .font(.title2)
            }
        }
        .padding()
        .background(isSelected ? Color.green.opacity(0.1) : Color.cardFill)
        .clipShape(.rect(cornerRadius: 20))
    }

    private func formatWeight(_ w: Double) -> String {
        WeightConverter.format(w, unit: weightUnit, includeUnit: false)
    }
}
