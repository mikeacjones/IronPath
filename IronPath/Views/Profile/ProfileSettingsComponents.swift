import SwiftUI

// MARK: - App Settings Section

struct AppSettingsSection: View {
    @State private var appSettings = AppSettings.shared

    var body: some View {
        Section {
            Toggle(isOn: $appSettings.showYouTubeVideos) {
                Label("Show Exercise Videos", systemImage: "play.rectangle")
            }

            Toggle(isOn: $appSettings.showFormTips) {
                Label("Show Form Tips", systemImage: "lightbulb")
            }

            Toggle(isOn: $appSettings.showWorkoutSummary) {
                Label("Workout Summary", systemImage: "text.bubble")
            }
        } header: {
            Text("App Settings")
        } footer: {
            Text("Control what's displayed in the exercise detail view and workout completion screen.")
        }
    }
}

// MARK: - Notifications Section

struct NotificationsSection: View {
    @State private var appSettings = AppSettings.shared

    var body: some View {
        Section {
            soundPicker
            volumeControl
            previewButton
        } header: {
            Text("Notifications")
        } footer: {
            Text("Choose the sound that plays when your rest timer completes. Higher volume settings include vibration. The sound will play whether the app is in the foreground or background.")
        }
    }

    private var soundPicker: some View {
        Picker(selection: $appSettings.restNotificationSound) {
            ForEach(RestNotificationSound.allCases, id: \.self) { sound in
                Text(sound.displayName).tag(sound)
            }
        } label: {
            Label("Rest Timer Sound", systemImage: "speaker.wave.2")
        }
    }

    private var volumeControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Volume", systemImage: volumeIcon)
                Spacer()
                Text("\(Int(appSettings.restNotificationVolume * 100))%")
                    .foregroundStyle(.secondary)
            }
            Slider(value: $appSettings.restNotificationVolume, in: 0.1...1.0, step: 0.1)
        }
        .disabled(appSettings.restNotificationSound == .none)
    }

    private var previewButton: some View {
        Button {
            appSettings.restNotificationSound.playSound()
        } label: {
            Label("Preview Sound", systemImage: "play.circle")
        }
        .disabled(appSettings.restNotificationSound == .none)
    }

    private var volumeIcon: String {
        if appSettings.restNotificationVolume > 0.7 {
            return "speaker.wave.3"
        } else if appSettings.restNotificationVolume > 0.3 {
            return "speaker.wave.2"
        } else {
            return "speaker.wave.1"
        }
    }
}

// MARK: - Data Management Section

struct DataManagementSection: View {
    @Environment(AppState.self) var appState
    @Environment(DependencyContainer.self) private var dependencies
    @State private var showingExportOptions = false
    @State private var showingResetConfirmation = false
    @State private var exportData: ExportData?

    var body: some View {
        Section {
            exportButton
            clearDataButton
        } header: {
            Text("Data Management")
        } footer: {
            Text("Export your workout history or clear all data to start fresh")
        }
    }

    private var exportButton: some View {
        Button {
            showingExportOptions = true
        } label: {
            Label("Export Workout Data", systemImage: "square.and.arrow.up")
        }
        .confirmationDialog("Export Workout Data", isPresented: $showingExportOptions, titleVisibility: .visible) {
            Button("Export as JSON") {
                if let data = dependencies.workoutDataManager.exportHistoryAsJSON(),
                   let string = String(data: data, encoding: .utf8) {
                    exportData = ExportData(content: string, filename: "workout_history.json")
                }
            }
            Button("Export as CSV") {
                let csv = dependencies.workoutDataManager.exportHistoryAsCSV()
                exportData = ExportData(content: csv, filename: "workout_history.csv")
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose a format for your workout data export")
        }
        .sheet(item: $exportData) { data in
            ShareSheet(items: [data.temporaryFileURL].compactMap { $0 })
        }
    }

    private var clearDataButton: some View {
        Button(role: .destructive) {
            showingResetConfirmation = true
        } label: {
            Label("Clear All Data", systemImage: "trash")
        }
        .alert("Clear All Data?", isPresented: $showingResetConfirmation) {
            Button("Clear All Data", role: .destructive) {
                Task {
                    await AppDataReset.clearAll(appState: appState)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes all workout history, plans, your profile, gym settings, and custom exercises from this device and iCloud. This can't be undone.")
        }
    }
}

// MARK: - Custom Equipment Section

struct CustomEquipmentSection: View {
    var body: some View {
        Section {
            NavigationLink {
                EquipmentManagerView()
            } label: {
                Label("Equipment Manager", systemImage: "wrench.and.screwdriver")
            }
        } header: {
            Text("Custom Equipment")
        } footer: {
            Text("Add custom equipment and machines to your library")
        }
    }
}

