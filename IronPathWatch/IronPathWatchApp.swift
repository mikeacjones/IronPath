import SwiftUI

@main
struct IronPathWatchApp: App {
    @State private var store = WatchWorkoutStore()

    var body: some Scene {
        WindowGroup {
            Group {
                if store.session != nil {
                    WorkoutView()
                } else {
                    HomeView()
                }
            }
            .environment(store)
            .task { store.activate() }
        }
    }
}
