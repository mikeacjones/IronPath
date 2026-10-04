import SwiftUI

/// Unified sheet for adding exercises to workouts (active or historical)
/// Provides library browsing and a form for creating custom exercises
struct AddExerciseSheet: View {
    let existingExercises: [String]
    let userProfile: UserProfile?
    let onAdd: (Exercise) -> Void

    @Environment(\.dismiss) var dismiss
    @State private var selectedTab = 0
    @State private var searchText = ""
    @State private var selectedMuscleGroup: MuscleGroup?
    @State private var selectedEquipment: Equipment?

    @State private var customExercises = CustomExerciseStore.shared

    var filteredExercises: [Exercise] {
        var results = ExerciseDatabase.shared.exercises + customExercises.exercises

        // Filter out exercises already in workout
        let existing = Set(existingExercises.map(Exercise.lookupKey(for:)))
        results = results.filter { !existing.contains($0.lookupKey) }

        if !searchText.isEmpty {
            results = results.filter { $0.name.lowercased().contains(searchText.lowercased()) }
        }

        if let muscleGroup = selectedMuscleGroup {
            results = results.filter {
                $0.primaryMuscleGroups.contains(muscleGroup) ||
                $0.secondaryMuscleGroups.contains(muscleGroup)
            }
        }

        if let equipment = selectedEquipment {
            results = results.filter { $0.equipment == equipment }
        }

        return results.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Tab selector
                Picker("Source", selection: $selectedTab) {
                    Text("Library").tag(0)
                    Text("Custom").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == 0 {
                    // Exercise Library
                    VStack(spacing: 0) {
                        // Filters
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                Menu {
                                    Button("All Muscles") { selectedMuscleGroup = nil }
                                    Divider()
                                    ForEach(MuscleGroup.allCases, id: \.self) { muscle in
                                        Button(muscle.rawValue) { selectedMuscleGroup = muscle }
                                    }
                                } label: {
                                    FilterChip(
                                        title: selectedMuscleGroup?.rawValue ?? "Muscle",
                                        isActive: selectedMuscleGroup != nil
                                    )
                                }

                                Menu {
                                    Button("All Equipment") { selectedEquipment = nil }
                                    Divider()
                                    ForEach(Equipment.allCases, id: \.self) { equip in
                                        Button(equip.rawValue) { selectedEquipment = equip }
                                    }
                                } label: {
                                    FilterChip(
                                        title: selectedEquipment?.rawValue ?? "Equipment",
                                        isActive: selectedEquipment != nil
                                    )
                                }

                                if selectedMuscleGroup != nil || selectedEquipment != nil {
                                    Button {
                                        selectedMuscleGroup = nil
                                        selectedEquipment = nil
                                    } label: {
                                        Text("Clear")
                                            .font(.subheadline)
                                            .foregroundStyle(.red)
                                    }
                                }
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                        }
                        .background(Color(.systemGroupedBackground))

                        // Exercise list
                        List(filteredExercises) { exercise in
                            Button {
                                onAdd(exercise)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(exercise.name)
                                                .fontWeight(.medium)
                                            if exercise.isCustom {
                                                Text("Custom")
                                                    .font(.caption2)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.purple)
                                                    .foregroundStyle(.white)
                                                    .cornerRadius(4)
                                            }
                                        }
                                        Text("\(exercise.equipment.rawValue) • \(exercise.primaryMuscleGroups.map { $0.rawValue }.joined(separator: ", "))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundStyle(.green)
                                        .font(.title2)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                        .listStyle(.plain)
                    }
                    .searchable(text: $searchText, prompt: "Search exercises")
                } else {
                    Form {
                        CustomExerciseForm { exercise in
                            onAdd(exercise)
                            dismiss()
                        }

                        // Show custom exercises
                        if !customExercises.exercises.isEmpty {
                            Section {
                                ForEach(customExercises.exercises) { exercise in
                                    Button {
                                        onAdd(exercise)
                                        dismiss()
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(exercise.name)
                                                    .fontWeight(.medium)
                                                Text(exercise.equipment.rawValue)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "plus.circle.fill")
                                                .foregroundStyle(.green)
                                                .font(.title2)
                                        }
                                    }
                                    .foregroundStyle(.primary)
                                }
                                .onDelete { indexSet in
                                    customExercises.deleteExercises(at: indexSet)
                                }
                            } header: {
                                Text("Your Custom Exercises")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}
