import SwiftUI

// MARK: - Plate Calculator View

struct PlateCalculatorView: View {
    let totalWeight: Double
    let equipment: Equipment
    let exerciseName: String
    let weightUnitOverride: WeightUnit?
    let previousWeight: Double?

    init(
        totalWeight: Double,
        equipment: Equipment,
        exerciseName: String,
        weightUnitOverride: WeightUnit? = nil,
        previousWeight: Double? = nil
    ) {
        self.totalWeight = totalWeight
        self.equipment = equipment
        self.exerciseName = exerciseName
        self.weightUnitOverride = weightUnitOverride
        self.previousWeight = previousWeight
    }

    @Environment(\.dismiss) var dismiss
    @Environment(DependencyContainer.self) private var dependencies
    @State private var settings = GymSettings.shared
    @State private var showingPlateEditor = false
    @State private var customWeightText: String = ""
    @State private var localMachineWeight: Double = 0
    @State private var localIsSingleSided: Bool = false

    private var activeProfile: GymProfile {
        dependencies.gymProfileManager.activeProfile ?? .defaultProfile
    }

    /// Equipment Load as saved in the active Gym Profile
    private var savedLoad: EquipmentLoad {
        if let weightUnitOverride {
            return EquipmentLoad(profile: activeProfile, unit: weightUnitOverride)
        }
        // Use active workout unit if available, otherwise use gym profile unit
        return EquipmentLoad(profile: activeProfile, workout: dependencies.activeWorkoutManager.activeWorkout)
    }

    private var weightUnit: WeightUnit {
        savedLoad.unit
    }

    /// Equipment Load with this screen's unsaved sled/bar weight and single-sided edits applied,
    /// so the breakdown always matches what the screen shows
    private var equipmentLoad: EquipmentLoad {
        var profile = activeProfile
        profile.exerciseMachineWeights[exerciseName] = WeightUnit.convert(
            localMachineWeight,
            from: weightUnit,
            to: profile.preferredWeightUnit
        )
        profile.exerciseSingleSided[exerciseName] = localIsSingleSided
        return EquipmentLoad(profile: profile, unit: weightUnit)
    }

    private var station: EquipmentLoad.Station {
        equipmentLoad.on(equipment, exercise: exerciseName)
    }

    private var machineWeightLabel: String {
        switch equipment {
        case .legPress: return "Sled Weight"
        case .smithMachine: return "Bar Weight"
        default: return "Bar Weight"
        }
    }

    private var equipmentLabel: String {
        switch equipment {
        case .legPress: return "Leg Press"
        case .smithMachine: return "Smith Machine"
        case .squat: return "Squat Rack"
        default: return "Barbell"
        }
    }

    /// The weight the plates on screen make: the total if it is loadable,
    /// else the nearest loadable weight. Per-side figures follow this, not the target.
    private var shownWeight: Double {
        isValidWeight ? totalWeight : station.nearest(to: totalWeight)
    }

    private var plateWeight: Double {
        max(0, shownWeight - localMachineWeight)
    }

    private var weightPerSide: Double {
        localIsSingleSided ? plateWeight : plateWeight / 2
    }

    /// Available plates for this exercise, in the unit in effect
    private var currentPlates: [AvailablePlate] {
        settings.availablePlates(for: exerciseName).map {
            AvailablePlate(
                weight: equipmentLoad.weight($0.weight, from: activeProfile.preferredWeightUnit),
                count: $0.count
            )
        }
    }

    /// Plates for the total weight, or for the nearest loadable weight when it cannot be made exactly
    private var platesNeeded: [(Double, Int)] {
        let breakdown = station.breakdown(of: shownWeight)
        guard case let .plates(_, perSide, _)? = breakdown else { return [] }
        return perSide.map { ($0.plate, $0.count) }
    }

    private var isValidWeight: Bool {
        station.isLoadable(totalWeight)
    }

    private var hasCustomConfig: Bool {
        settings.hasCustomPlateConfig(for: exerciseName)
    }

    private var hasCustomMachineWeight: Bool {
        settings.hasCustomMachineWeight(for: exerciseName)
    }

    private var plateDifference: [(Double, Int)]? {
        guard let previousWeight, previousWeight > 0,
              let change = station.plateChange(from: previousWeight, to: totalWeight) else { return nil }
        return change.map { ($0.plate, $0.count) }
    }

    private var isAddingPlates: Bool {
        totalWeight > (previousWeight ?? 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    weightHeaderSection
                    machineWeightSection
                    singleSidedToggle
                    Divider()
                    weightPerSideSection
                    platesBreakdownSection
                    validationWarning
                    Divider()
                    availablePlatesButton
                    Spacer(minLength: 40)
                }
            }
            .navigationTitle("Plate Calculator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingPlateEditor) {
                AvailablePlatesEditor(exerciseName: exerciseName)
            }
            .onAppear {
                localMachineWeight = savedLoad.on(equipment, exercise: exerciseName).baseWeight ?? 0
                localIsSingleSided = settings.isSingleSided(for: exerciseName)
                if ![0.0, 20.0, 35.0, 45.0].contains(localMachineWeight) {
                    customWeightText = formatWeight(localMachineWeight)
                }
            }
        }
    }

    private var weightHeaderSection: some View {
        VStack(spacing: 8) {
            Text("Total Weight")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("\(formatWeight(totalWeight)) \(weightUnit.abbreviation)")
                .font(.system(size: 48, weight: .bold))
            Text(equipmentLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            if hasCustomConfig || hasCustomMachineWeight {
                Text("Custom settings for \(exerciseName)")
                    .font(.caption2)
                    .foregroundStyle(.blue)
            }
        }
        .padding(.top)
    }

    private var machineWeightSection: some View {
        VStack(spacing: 8) {
            Text(machineWeightLabel)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                ForEach([0.0, 20.0, 35.0, 45.0], id: \.self) { weight in
                    Button {
                        localMachineWeight = weight
                        saveMachineWeight()
                    } label: {
                        Text("\(formatWeight(weight))")
                            .font(.subheadline)
                            .fontWeight(localMachineWeight == weight ? .bold : .regular)
                            .frame(minWidth: 44)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .background(localMachineWeight == weight ? Color.blue : Color(.systemGray5))
                            .foregroundStyle(localMachineWeight == weight ? .white : .primary)
                            .cornerRadius(8)
                    }
                }
            }

            HStack {
                Text("Custom:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("", text: $customWeightText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .onChange(of: customWeightText) { _, newValue in
                        if let weight = Double(newValue) {
                            localMachineWeight = weight
                            saveMachineWeight()
                        }
                    }
                Text(weightUnit.abbreviation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if hasCustomMachineWeight {
                Text("Saved for \(exerciseName)")
                    .font(.caption2)
                    .foregroundStyle(.blue)
            }
        }
    }

    private var singleSidedToggle: some View {
        VStack(spacing: 4) {
            Toggle(isOn: $localIsSingleSided) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Single-sided")
                        .font(.subheadline)
                    Text("Plates on one side only (e.g., T-Bar Row)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: localIsSingleSided) { _, newValue in
                settings.setSingleSided(newValue, for: exerciseName)
            }
        }
        .padding(.horizontal)
    }

    private var weightPerSideSection: some View {
        VStack(spacing: 8) {
            Text(localIsSingleSided ? "Total Plate Weight" : "Each Side")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("\(WeightConverter.format(weightPerSide, unit: weightUnit, includeUnit: false)) \(weightUnit.abbreviation)")
                .font(.title)
                .fontWeight(.semibold)
        }
    }

    @ViewBuilder
    private var platesBreakdownSection: some View {
        if weightPerSide == 0 {
            Text(localMachineWeight > 0 ? "\(machineWeightLabel) only - no plates needed" : "No plates needed")
                .foregroundStyle(.secondary)
                .padding()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(localIsSingleSided ? "Plates needed:" : "Plates per side:")
                    .font(.headline)

                ForEach(platesNeeded, id: \.0) { plate, count in
                    HStack {
                        PlateVisual(weight: plate)
                        Spacer()
                        Text("\(formatWeight(plate)) \(weightUnit.abbreviation)")
                            .fontWeight(.medium)
                        Text("× \(count)")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)
                }
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
            .padding(.horizontal)

            if let diff = plateDifference {
                plateDifferenceSection(diff: diff)
            }
        }
    }

    private func plateDifferenceSection(diff: [(Double, Int)]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Image(systemName: isAddingPlates ? "plus.circle.fill" : "minus.circle.fill")
                    .foregroundStyle(isAddingPlates ? .green : .orange)
                Text("From previous set:")
                    .font(.headline)
            }

            ForEach(diff, id: \.0) { plate, change in
                HStack {
                    PlateVisual(weight: plate)
                    Spacer()
                    Text("\(formatWeight(plate)) \(weightUnit.abbreviation)")
                        .fontWeight(.medium)
                    Text(change > 0 ? "+ \(change)" : "- \(abs(change))")
                        .foregroundStyle(change > 0 ? .green : .orange)
                        .fontWeight(.medium)
                }
                .padding(.horizontal)
            }
        }
        .padding()
        .background(isAddingPlates ? Color.green.opacity(0.1) : Color.orange.opacity(0.1))
        .cornerRadius(12)
        .padding(.horizontal)
    }

    @ViewBuilder
    private var validationWarning: some View {
        if !isValidWeight && totalWeight > 0 {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Can't make \(WeightConverter.format(totalWeight, unit: weightUnit, includeUnit: false)) \(weightUnit.abbreviation) exactly; showing nearest: \(WeightConverter.format(shownWeight, unit: weightUnit, includeUnit: false)) \(weightUnit.abbreviation)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
        }
    }

    private var availablePlatesButton: some View {
        Button {
            showingPlateEditor = true
        } label: {
            VStack(spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Available Plates")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            if hasCustomConfig {
                                Text("(Custom)")
                                    .font(.caption)
                                    .foregroundStyle(.blue)
                            }
                        }
                        Text(currentPlates.map { formatWeight($0.weight) }.joined(separator: ", ") + " \(weightUnit.abbreviation)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "pencil.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.blue)
                }

                Text("Tap to customize plates for this exercise")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }

    private func saveMachineWeight() {
        settings.setMachineWeight(
            WeightUnit.convert(localMachineWeight, from: weightUnit, to: activeProfile.preferredWeightUnit),
            for: exerciseName
        )
        if [0.0, 20.0, 35.0, 45.0].contains(localMachineWeight) {
            customWeightText = ""
        }
    }

    private func formatWeight(_ w: Double) -> String {
        WeightConverter.format(w, unit: weightUnit, includeUnit: false)
    }
}
