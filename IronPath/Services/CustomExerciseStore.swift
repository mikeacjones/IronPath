import Foundation
import SwiftUI

/// User-created exercises. Each exercise is stored as its own synced record.
@Observable
@MainActor
final class CustomExerciseStore {
    static let shared = CustomExerciseStore(store: .shared)

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private var remoteChangeObserver: NSObjectProtocol?

    private(set) var exercises: [Exercise] = []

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
        exercises = store.values(.customExercise, as: Exercise.self)
            .map { exercise in
                var custom = exercise
                custom.isCustom = true
                return custom
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Duplicate Checking

    /// Whether an exercise with this name already exists (custom or built-in)
    func exerciseExists(name: String) -> Bool {
        let key = Exercise.lookupKey(for: name)
        if exercises.contains(where: { $0.lookupKey == key }) {
            return true
        }
        return ExerciseDatabase.shared.exercises.contains {
            $0.lookupKey == key || $0.alternateNames.contains { Exercise.lookupKey(for: $0) == key }
        }
    }

    // MARK: - Add

    /// - Throws: EquipmentError.duplicateExercise if an exercise with the same name exists
    func addExercise(_ exercise: Exercise) throws {
        if exerciseExists(name: exercise.name) {
            throw EquipmentError.duplicateExercise(name: exercise.name)
        }
        insert(exercise)
    }

    /// Batch add, skipping duplicates.
    func addExercises(_ newExercises: [Exercise]) -> (added: [Exercise], skipped: [Exercise]) {
        var added: [Exercise] = []
        var skipped: [Exercise] = []
        for exercise in newExercises {
            if exerciseExists(name: exercise.name) {
                skipped.append(exercise)
            } else {
                added.append(insert(exercise))
            }
        }
        return (added, skipped)
    }

    @discardableResult
    private func insert(_ exercise: Exercise) -> Exercise {
        var custom = exercise
        custom.isCustom = true
        store.upsert(custom, kind: .customExercise, id: custom.id, sortDate: Date())
        exercises.append(custom)
        exercises.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        ExerciseSimilarityService.shared.updateSimilaritiesForCustomExercise(custom)
        return custom
    }

    // MARK: - Update & Delete

    func updateExercise(_ exercise: Exercise) {
        guard let index = exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
        let oldName = exercises[index].name
        var custom = exercise
        custom.isCustom = true
        exercises[index] = custom
        store.upsert(custom, kind: .customExercise, id: custom.id, sortDate: Date())

        if oldName != custom.name {
            ExerciseSimilarityService.shared.removeSimilaritiesForCustomExercise(named: oldName)
        }
        ExerciseSimilarityService.shared.updateSimilaritiesForCustomExercise(custom)
    }

    func deleteExercise(id: UUID) {
        if let exercise = exercises.first(where: { $0.id == id }) {
            ExerciseSimilarityService.shared.removeSimilaritiesForCustomExercise(named: exercise.name)
        }
        exercises.removeAll { $0.id == id }
        store.delete(.customExercise, id: id)
    }

    func deleteExercises(at offsets: IndexSet) {
        let ids = offsets.compactMap { exercises.indices.contains($0) ? exercises[$0].id : nil }
        for id in ids {
            deleteExercise(id: id)
        }
    }

    func deleteAll() {
        for exercise in exercises {
            ExerciseSimilarityService.shared.removeSimilaritiesForCustomExercise(named: exercise.name)
        }
        exercises = []
        store.deleteAll(.customExercise)
    }

    // MARK: - Query

    func getExercises(forCustomEquipmentId id: UUID) -> [Exercise] {
        exercises.filter { $0.customEquipmentId == id }
    }
}
