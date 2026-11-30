import Foundation

// MARK: - Exercise Preference Manager

/// User preferences for which exercises generated workouts should favor or avoid.
/// Each non-default preference is stored as its own synced record keyed by exercise name.
@Observable
@MainActor
final class ExercisePreferenceManager {
    static let shared = ExercisePreferenceManager(store: .shared)

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private var remoteChangeObserver: NSObjectProtocol?

    private(set) var preferences: [String: ExercisePreferenceEntry] = [:]

    init(store: DocumentStore) {
        self.store = store
        reload()
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .documentStoreDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func reload() {
        let entries = store.values(.exercisePreference, as: ExercisePreferenceEntry.self)
        var byName: [String: ExercisePreferenceEntry] = [:]
        for entry in entries {
            let key = Exercise.lookupKey(for: entry.exerciseName)
            if let existing = byName[key], existing.updatedAt >= entry.updatedAt { continue }
            byName[key] = entry
        }
        preferences = byName
    }

    static func documentID(for exerciseName: String) -> UUID {
        StableUUID.make(namespace: "exercisePreference", key: Exercise.lookupKey(for: exerciseName))
    }

    // MARK: - Public API

    func getPreference(for exerciseName: String) -> ExerciseSuggestionPreference {
        preferences[Exercise.lookupKey(for: exerciseName)]?.preference ?? .normal
    }

    func setPreference(_ preference: ExerciseSuggestionPreference, for exerciseName: String) {
        let key = Exercise.lookupKey(for: exerciseName)
        let id = Self.documentID(for: exerciseName)

        if preference == .normal {
            preferences.removeValue(forKey: key)
            store.delete(.exercisePreference, id: id)
        } else {
            let entry = ExercisePreferenceEntry(exerciseName: exerciseName, preference: preference, updatedAt: Date())
            preferences[key] = entry
            store.upsert(entry, kind: .exercisePreference, id: id, sortDate: entry.updatedAt)
        }
    }

    func getAllCustomPreferences() -> [ExercisePreferenceEntry] {
        Array(preferences.values).sorted { $0.exerciseName < $1.exerciseName }
    }

    func getPreferredExercises() -> [String] {
        preferences.values.filter { $0.preference == .preferMore }.map(\.exerciseName)
    }

    func getAvoidedExercises() -> [String] {
        preferences.values.filter { $0.preference == .preferLess }.map(\.exerciseName)
    }

    func getBlockedExercises() -> [String] {
        preferences.values.filter { $0.preference == .doNotSuggest }.map(\.exerciseName)
    }

    func isExerciseBlocked(_ exerciseName: String) -> Bool {
        getPreference(for: exerciseName) == .doNotSuggest
    }

    func clearAllPreferences() {
        preferences.removeAll()
        store.deleteAll(.exercisePreference)
    }

    func resetPreference(for exerciseName: String) {
        setPreference(.normal, for: exerciseName)
    }
}

// MARK: - Exercise Filtering Extension

extension ExercisePreferenceManager {
    /// Removes blocked exercises.
    func filterExercises(_ exercises: [Exercise]) -> [Exercise] {
        exercises.filter { getPreference(for: $0.name) != .doNotSuggest }
    }

    /// Sorts preferred first, avoided last.
    func sortByPreference(_ exercises: [Exercise]) -> [Exercise] {
        let order: [ExerciseSuggestionPreference] = [.preferMore, .normal, .preferLess, .doNotSuggest]
        return exercises.sorted { ex1, ex2 in
            let idx1 = order.firstIndex(of: getPreference(for: ex1.name)) ?? 1
            let idx2 = order.firstIndex(of: getPreference(for: ex2.name)) ?? 1
            return idx1 < idx2
        }
    }
}
