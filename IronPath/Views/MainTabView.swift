import SwiftUI

// MARK: - Main Tab View

/// The main tab navigation container for the app
struct MainTabView: View {
    private enum AppTab: Hashable {
        case workout, history, progress, profile
    }

    @State private var selectedTab: AppTab = .workout

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Workout", systemImage: "figure.strengthtraining.traditional", value: AppTab.workout) {
                WorkoutView()
            }

            Tab("History", systemImage: "calendar", value: AppTab.history) {
                HistoryView()
            }

            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                ProgressTabView()
            }

            Tab("Profile", systemImage: "person.circle", value: AppTab.profile) {
                ProfileView()
            }
        }
    }
}
