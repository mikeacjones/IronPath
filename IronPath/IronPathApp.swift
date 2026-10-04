import SwiftUI

@main
struct IronPathApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState: AppState
    @State private var dependencyContainer: DependencyContainer

    init() {
        if !AppEnvironment.usesEphemeralStorage {
            LegacyDataMigrator.migrateLocalDataIfNeeded(store: .shared)
        }
        let appState = AppState(store: .shared, defaults: AppEnvironment.defaults)
        UITestSeeder.seedIfRequested(appState: appState, dependencies: .shared)
        _appState = State(initialValue: appState)
        _dependencyContainer = State(initialValue: DependencyContainer.shared)
        if !AppEnvironment.isRunningUnitTests {
            WatchSyncManager.shared.start()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(dependencyContainer)
                .environment(\.dependencyContainer, dependencyContainer)
                .task {
                    await LegacyDataMigrator.migrateCloudKitDataIfNeeded(store: .shared)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .inactive || newPhase == .background {
                        ActiveWorkoutManager.shared.forceSave()
                        GymProfileManager.shared.flushPendingSaves()
                    }
                }
        }
    }
}

/// Global app state: the user's profile and onboarding status.
@Observable
@MainActor
final class AppState {
    private static let onboardingKey = LegacyDataMigrator.LegacyKey.onboarding

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var remoteChangeObserver: NSObjectProtocol?

    private(set) var userProfile: UserProfile?
    private(set) var isOnboarded: Bool = false

    init(store: DocumentStore? = nil, defaults: UserDefaults = AppEnvironment.defaults) {
        self.store = store ?? .shared
        self.defaults = defaults
        reload()
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .documentStoreDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// A synced profile from another device also counts as onboarded.
    func reload() {
        userProfile = store.value(.userProfile, id: LegacyDataMigrator.userProfileDocumentID, as: UserProfile.self)
        isOnboarded = defaults.bool(forKey: Self.onboardingKey) || userProfile != nil
    }

    func completeOnboarding(profile: UserProfile) {
        updateProfile(profile)
        defaults.set(true, forKey: Self.onboardingKey)
        isOnboarded = true
    }

    func updateProfile(_ profile: UserProfile) {
        var updated = profile
        updated.updatedAt = Date()
        userProfile = updated
        store.upsert(updated, kind: .userProfile, id: LegacyDataMigrator.userProfileDocumentID, sortDate: updated.createdAt)
    }

    /// Returns the app to onboarding. The profile is removed so it isn't restored by sync.
    func resetOnboarding() {
        store.delete(.userProfile, id: LegacyDataMigrator.userProfileDocumentID)
        defaults.set(false, forKey: Self.onboardingKey)
        userProfile = nil
        isOnboarded = false
    }
}
