import SwiftUI

// MARK: - Rest-Pause Set Row

struct RestPauseSetRow: View {
    let set: ExerciseSet
    let setIndex: Int
    let exerciseName: String
    let equipment: Equipment
    let onUpdate: (ExerciseSet) -> Void
    let onLog: (SetLogging.Event) -> Void
    let isLiveWorkout: Bool
    let isPendingWorkout: Bool

    @Environment(\.equipmentLoad) private var load
    @State private var localConfig: RestPauseConfig
    @State private var weight: Double?
    @State private var showEditSheet = false

    init(
        set: ExerciseSet,
        setIndex: Int,
        exerciseName: String,
        equipment: Equipment,
        onUpdate: @escaping (ExerciseSet) -> Void,
        onLog: @escaping (SetLogging.Event) -> Void = { _ in },
        isLiveWorkout: Bool = true,
        isPendingWorkout: Bool = false
    ) {
        self.set = set
        self.setIndex = setIndex
        self.exerciseName = exerciseName
        self.equipment = equipment
        self.onUpdate = onUpdate
        self.onLog = onLog
        self.isLiveWorkout = isLiveWorkout
        self.isPendingWorkout = isPendingWorkout
        _localConfig = State(initialValue: set.restPauseConfig ?? RestPauseConfig())
        _weight = State(initialValue: set.weight)
    }

    var isCompleted: Bool {
        localConfig.miniSets.allSatisfy { $0.isCompleted }
    }

    var completedMiniSetsCount: Int {
        localConfig.miniSets.filter { $0.isCompleted }.count
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: "pause.circle.fill")
                        .foregroundStyle(.green)
                    Text("Rest-Pause \(set.setNumber)")
                        .font(.headline)
                }

                Spacer()

                Text("\(completedMiniSetsCount)/\(localConfig.miniSets.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    showEditSheet = true
                } label: {
                    Image(systemName: "pencil.circle")
                        .foregroundStyle(.blue)
                }
            }
            .padding(.horizontal)
            .padding(.top)

            HStack {
                Text("Weight:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                WeightField($weight, placeholder: load.unit.abbreviation)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .onChange(of: weight) { _, newValue in
                        if let weightValue = newValue {
                            var updatedSet = set
                            updatedSet.weight = weightValue
                            onUpdate(updatedSet)
                        }
                    }

                Text(load.unit.abbreviation)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding(.horizontal)

            ForEach(localConfig.miniSets.indices, id: \.self) { index in
                MiniSetRow(
                    miniSet: localConfig.miniSets[index],
                    isFirstSet: index == 0,
                    isLiveWorkout: isLiveWorkout,
                    isPendingWorkout: isPendingWorkout,
                    onUpdate: { updatedMiniSet in
                        localConfig.miniSets[index] = updatedMiniSet
                        saveConfig()
                    },
                    onLog: { event in
                        onLog(event)
                    },
                    part: index
                )
            }

            if isCompleted {
                HStack {
                    Text("Total:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(totalReps) reps")
                        .font(.caption)
                        .fontWeight(.medium)
                }
                .padding(.bottom, 8)
            }
        }
        .background(isCompleted ? Color.green.opacity(0.1) : Color.green.opacity(0.05))
        .onChange(of: set.restPauseConfig) { _, newConfig in
            // Set Logging changes the mini-sets, so the local copy follows the set
            if let newConfig, newConfig != localConfig {
                localConfig = newConfig
            }
        }
        .sheet(isPresented: $showEditSheet) {
            RestPauseConfigEditor(
                config: $localConfig,
                onSave: saveConfig
            )
        }
    }

    private var totalReps: Int {
        localConfig.miniSets.compactMap { $0.actualReps }.reduce(0, +)
    }

    private func saveConfig() {
        var updatedSet = set
        updatedSet.restPauseConfig = localConfig
        onUpdate(updatedSet)
    }
}

// MARK: - Mini Set Row

struct MiniSetRow: View {
    let miniSet: RestPauseMiniSet
    let isFirstSet: Bool
    let isLiveWorkout: Bool
    let isPendingWorkout: Bool
    let onUpdate: (RestPauseMiniSet) -> Void
    let onLog: (SetLogging.Event) -> Void
    let part: Int

    @State private var reps: String

    init(
        miniSet: RestPauseMiniSet,
        isFirstSet: Bool,
        isLiveWorkout: Bool = true,
        isPendingWorkout: Bool = false,
        onUpdate: @escaping (RestPauseMiniSet) -> Void,
        onLog: @escaping (SetLogging.Event) -> Void = { _ in },
        part: Int = 0
    ) {
        self.miniSet = miniSet
        self.isFirstSet = isFirstSet
        self.isLiveWorkout = isLiveWorkout
        self.isPendingWorkout = isPendingWorkout
        self.onUpdate = onUpdate
        self.onLog = onLog
        self.part = part

        _reps = State(initialValue: isPendingWorkout ? String(miniSet.targetReps) : (miniSet.actualReps.map { String($0) } ?? String(miniSet.targetReps)))
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                if isFirstSet {
                    Text("Initial")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "pause")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Text("Pause \(miniSet.miniSetNumber)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 50)

            Text("Target: \(miniSet.targetReps)")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("reps", text: $reps)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 50)
                .onChange(of: reps) { _, newValue in
                    var updatedMiniSet = miniSet
                    if isPendingWorkout {
                        updatedMiniSet.targetReps = Int(newValue) ?? miniSet.targetReps
                    } else {
                        updatedMiniSet.actualReps = Int(newValue)
                    }
                    onUpdate(updatedMiniSet)
                }

            Text("reps")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            if isLiveWorkout && !isPendingWorkout {
                Button {
                    markComplete()
                } label: {
                    Image(systemName: miniSet.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(miniSet.isCompleted ? .green : .gray)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .onChange(of: miniSet.isCompleted) { _, nowCompleted in
            // Completion may have recorded different reps than the field holds,
            // such as the target for text that did not parse
            guard nowCompleted, !isPendingWorkout else { return }
            if let recordedReps = miniSet.actualReps, reps != String(recordedReps) {
                reps = String(recordedReps)
            }
        }
    }

    private func markComplete() {
        if miniSet.isCompleted {
            onLog(.uncomplete(part: part))
        } else {
            onLog(.complete(.init(reps: Int(reps)), part: part))
        }
    }
}

// MARK: - Rest-Pause Config Editor

struct RestPauseConfigEditor: View {
    @Binding var config: RestPauseConfig
    let onSave: () -> Void
    @Environment(\.dismiss) var dismiss

    @State private var numberOfPauses: Int
    @State private var pauseDuration: Double

    init(config: Binding<RestPauseConfig>, onSave: @escaping () -> Void) {
        self._config = config
        self.onSave = onSave
        _numberOfPauses = State(initialValue: config.wrappedValue.numberOfPauses)
        _pauseDuration = State(initialValue: config.wrappedValue.pauseDuration)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Number of Pauses: \(numberOfPauses)", value: $numberOfPauses, in: 1...4)

                    VStack(alignment: .leading) {
                        Text("Pause Duration: \(Int(pauseDuration)) seconds")
                        Slider(value: $pauseDuration, in: 5...30, step: 5)
                    }
                } header: {
                    Text("Rest-Pause Configuration")
                } footer: {
                    Text("Rest-pause uses brief \(Int(pauseDuration))s rests to extend the set. Typical: 10-20s")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("How Rest-Pause Works:")
                            .font(.subheadline)
                            .fontWeight(.medium)

                        Text("1. Perform reps to near failure")
                        Text("2. Rest \(Int(pauseDuration)) seconds")
                        Text("3. Perform more reps (typically 2-4)")
                        Text("4. Repeat \(numberOfPauses) time(s)")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit Rest-Pause")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        applyChanges()
                        dismiss()
                    }
                }
            }
        }
    }

    private func applyChanges() {
        config.numberOfPauses = numberOfPauses
        config.pauseDuration = pauseDuration

        let expectedCount = numberOfPauses + 1
        if config.miniSets.count != expectedCount {
            config.miniSets = [RestPauseMiniSet(miniSetNumber: 0, targetReps: 8)]
            for i in 1...numberOfPauses {
                config.miniSets.append(RestPauseMiniSet(miniSetNumber: i, targetReps: 4))
            }
        }

        onSave()
    }
}
