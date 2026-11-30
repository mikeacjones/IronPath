import SwiftUI

/// Form fields for creating a custom exercise. Movement pattern and muscles drive plan
/// selection and swap suggestions, so they're required.
struct CustomExerciseForm: View {
    @Environment(DependencyContainer.self) private var dependencies
    var customEquipmentId: UUID?
    var defaultEquipment: Equipment = .dumbbells
    let onSave: (Exercise) -> Void

    @State private var name = ""
    @State private var equipment: Equipment = .dumbbells
    @State private var primaryMuscles: Set<MuscleGroup> = []
    @State private var secondaryMuscles: Set<MuscleGroup> = []
    @State private var movementPattern: MovementPattern = .isolation
    @State private var difficulty: ExerciseDifficulty = .intermediate
    @State private var isUnilateral = false
    @State private var supportsTiming = false
    @State private var requiresBench = false
    @State private var errorMessage: String?
    @State private var didLoadDefaults = false

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !primaryMuscles.isEmpty
    }

    var body: some View {
        Section("Exercise") {
            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("custom_exercise_name")
            if customEquipmentId == nil {
                Picker("Equipment", selection: $equipment) {
                    ForEach(Equipment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Picker("Difficulty", selection: $difficulty) {
                ForEach(ExerciseDifficulty.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Movement", selection: $movementPattern) {
                ForEach(MovementPattern.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("One arm / one leg at a time", isOn: $isUnilateral)
            Toggle("Can be timed", isOn: $supportsTiming)
            if equipment != .bench {
                Toggle("Needs a bench", isOn: $requiresBench)
                    .accessibilityIdentifier("custom_exercise_requires_bench")
            }
        }

        Section {
            MuscleChipGrid(selection: $primaryMuscles, excluded: [])
        } header: {
            Text("Primary Muscles")
        } footer: {
            Text("Muscles this exercise mainly trains. Counts as a full set toward weekly volume.")
        }

        Section {
            MuscleChipGrid(selection: $secondaryMuscles, excluded: primaryMuscles)
        } header: {
            Text("Secondary Muscles")
        } footer: {
            Text("Counts as half a set toward weekly volume.")
        }

        if let errorMessage {
            Section {
                Text(errorMessage).foregroundStyle(.red)
            }
        }

        Section {
            Button {
                save()
            } label: {
                Text("Save Exercise")
                    .frame(maxWidth: .infinity)
            }
            .disabled(!canSave)
            .accessibilityIdentifier("save_custom_exercise_button")
        }
        .onAppear {
            guard !didLoadDefaults else { return }
            didLoadDefaults = true
            equipment = defaultEquipment
        }
    }

    private func save() {
        let exercise = Exercise(
            name: trimmedName,
            primaryMuscleGroups: primaryMuscles,
            secondaryMuscleGroups: secondaryMuscles.subtracting(primaryMuscles),
            equipment: equipment,
            difficulty: difficulty,
            isCustom: true,
            customEquipmentId: customEquipmentId,
            movementPattern: movementPattern,
            isUnilateral: isUnilateral,
            supportsTiming: supportsTiming,
            multiplier: equipment == .dumbbells && !isUnilateral ? 2.0 : 1.0,
            requiresBench: requiresBench && equipment != .bench
        )
        do {
            try dependencies.customExerciseStore.addExercise(exercise)
            errorMessage = nil
            name = ""
            primaryMuscles = []
            secondaryMuscles = []
            requiresBench = false
            onSave(exercise)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Multi-select grid of muscle groups.
struct MuscleChipGrid: View {
    @Binding var selection: Set<MuscleGroup>
    let excluded: Set<MuscleGroup>

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
            ForEach(MuscleGroup.allCases.filter { !excluded.contains($0) }, id: \.self) { muscle in
                let isSelected = selection.contains(muscle)
                Button {
                    if isSelected { selection.remove(muscle) } else { selection.insert(muscle) }
                } label: {
                    Text(muscle.rawValue)
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(isSelected ? Color.blue : Color.cardFill)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}
