import SwiftUI

// MARK: - Edit Profile View

struct EditProfileView: View {
    let profile: UserProfile
    let onSave: (UserProfile) -> Void
    @Environment(\.dismiss) var dismiss

    @State private var name: String
    @State private var fitnessLevel: FitnessLevel
    @State private var selectedGoals: Set<FitnessGoal>
    @State private var selectedEquipment: Set<Equipment>
    @State private var workoutDuration: Int
    @State private var workoutsPerWeek: Int
    @State private var restTime: Int
    @State private var bodyweight: Double?

    private let weightUnit = GymSettings.shared.preferredWeightUnit

    init(profile: UserProfile, onSave: @escaping (UserProfile) -> Void) {
        self.profile = profile
        self.onSave = onSave
        let unit = GymSettings.shared.preferredWeightUnit
        _bodyweight = State(initialValue: profile.bodyweightKg.map { (WeightUnit.convert($0, from: .kilograms, to: unit) * 10).rounded() / 10 })

        _name = State(initialValue: profile.name)
        _fitnessLevel = State(initialValue: profile.fitnessLevel)
        _selectedGoals = State(initialValue: profile.goals)
        _selectedEquipment = State(initialValue: profile.availableEquipment)
        _workoutDuration = State(initialValue: profile.workoutPreferences.preferredWorkoutDuration)
        _workoutsPerWeek = State(initialValue: profile.workoutPreferences.workoutsPerWeek)
        _restTime = State(initialValue: profile.workoutPreferences.preferredRestTime)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Personal Info") {
                    TextField("Name", text: $name)

                    Picker("Fitness Level", selection: $fitnessLevel) {
                        ForEach(FitnessLevel.allCases, id: \.self) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }

                    HStack {
                        Text("Bodyweight")
                        Spacer()
                        TextField("Optional", value: $bodyweight, format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                            .accessibilityIdentifier("bodyweight_field")
                        Text(weightUnit.abbreviation)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Goals") {
                    ForEach(FitnessGoal.allCases, id: \.self) { goal in
                        Toggle(goal.rawValue, isOn: Binding(
                            get: { selectedGoals.contains(goal) },
                            set: { isSelected in
                                if isSelected {
                                    selectedGoals.insert(goal)
                                } else {
                                    selectedGoals.remove(goal)
                                }
                            }
                        ))
                    }
                }

                Section("Equipment") {
                    ForEach(Equipment.allCases, id: \.self) { equipment in
                        Toggle(equipment.rawValue, isOn: Binding(
                            get: { selectedEquipment.contains(equipment) },
                            set: { isSelected in
                                if isSelected {
                                    selectedEquipment.insert(equipment)
                                } else {
                                    selectedEquipment.remove(equipment)
                                }
                            }
                        ))
                    }
                }

                Section("Workout Preferences") {
                    Stepper("Duration: \(workoutDuration) min", value: $workoutDuration, in: 15...120, step: 5)
                    Stepper("Per Week: \(workoutsPerWeek)", value: $workoutsPerWeek, in: 1...7)
                    Stepper("Rest Time: \(restTime)s", value: $restTime, in: 30...180, step: 15)
                }
            }
            .navigationTitle("Edit Profile")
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
                    .disabled(name.isEmpty || selectedGoals.isEmpty || selectedEquipment.isEmpty)
                }
            }
        }
    }

    private func saveProfile() {
        var updatedProfile = profile
        updatedProfile.name = name
        updatedProfile.fitnessLevel = fitnessLevel
        updatedProfile.goals = selectedGoals
        updatedProfile.availableEquipment = selectedEquipment
        updatedProfile.workoutPreferences.preferredWorkoutDuration = workoutDuration
        updatedProfile.workoutPreferences.workoutsPerWeek = workoutsPerWeek
        updatedProfile.workoutPreferences.preferredRestTime = restTime
        updatedProfile.bodyweightKg = bodyweight.flatMap { $0 > 0 ? WeightUnit.convert($0, from: weightUnit, to: .kilograms) : nil }
        updatedProfile.updatedAt = Date()
        onSave(updatedProfile)
    }
}

// MARK: - Profile Technique Mode Picker

/// A picker row for selecting technique requirement mode in profile settings
struct ProfileTechniqueModePicker: View {
    let title: String
    let description: String
    let icon: String
    let iconColor: Color
    @Binding var selection: TechniqueRequirementMode

    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundStyle(iconColor)
                .frame(width: 24)

            VStack(alignment: .leading) {
                Text(title)
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker("", selection: $selection) {
                ForEach(TechniqueRequirementMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
    }
}
