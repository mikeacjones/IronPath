import Foundation
import Testing
@testable import IronPath

@MainActor
@Suite("HistoricalWorkoutEditorViewModel")
struct HistoricalWorkoutEditorViewModelTests {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeEditor(
        editing workout: Workout? = nil,
        unit: WeightUnit = .pounds,
        saved: [Workout] = []
    ) -> (editor: HistoricalWorkoutEditorViewModel, history: WorkoutHistory) {
        let history = WorkoutHistory.inMemory(saved)
        let nowValue = now
        let editor = HistoricalWorkoutEditorViewModel(
            editing: workout,
            newWorkoutUnit: unit,
            history: HistoryViewModel(history: history),
            now: { nowValue }
        )
        return (editor, history)
    }

    private func fillNewWorkout(_ editor: HistoricalWorkoutEditorViewModel, weight: Double = 60) {
        editor.name = "Push"
        editor.exerciseEditor.addExerciseFromLibrary(TestData.benchPress)
        var exercise = editor.exerciseEditor.workout.exercises[0]
        for index in exercise.sets.indices { exercise.sets[index].weight = weight }
        editor.exerciseEditor.updateExercise(exercise)
    }

    private func savedWorkout(name: String = "Old", at date: Date, unit: WeightUnit = .pounds) -> Workout {
        Workout(
            name: name,
            exercises: [TestData.workoutExercise(exercise: TestData.benchPress, orderIndex: 0)],
            createdAt: date,
            startedAt: date.addingTimeInterval(-3600),
            completedAt: date,
            weightUnit: unit
        )
    }

    // MARK: - Unit

    @Test("A new workout under a kg profile is shown and stored in kg")
    func newWorkoutTakesProfileUnit() throws {
        let (editor, history) = makeEditor(unit: .kilograms)
        #expect(editor.unit == .kilograms)
        fillNewWorkout(editor, weight: 60)

        let saved = try #require(editor.save())

        #expect(saved.weightUnit == .kilograms)
        let stored = try #require(history.workouts.first)
        #expect(stored.weightUnit == .kilograms)
        #expect(stored.exercises[0].sets.allSatisfy { $0.weight == 60 })
    }

    @Test("A new workout under a lbs profile is stored in lbs")
    func newWorkoutInPounds() throws {
        let (editor, _) = makeEditor(unit: .pounds)
        fillNewWorkout(editor)
        let saved = try #require(editor.save())
        #expect(saved.weightUnit == .pounds)
    }

    @Test("An existing workout keeps its own unit whatever the profile unit")
    func existingKeepsUnit() throws {
        let old = savedWorkout(at: now.addingTimeInterval(-86_400), unit: .pounds)
        let (editor, history) = makeEditor(editing: old, unit: .kilograms, saved: [old])
        #expect(editor.unit == .pounds)

        let saved = try #require(editor.save())

        #expect(saved.weightUnit == .pounds)
        #expect(history.workouts.first?.weightUnit == .pounds)
    }

    // MARK: - Save path

    @Test("Adding saves a new workout with completed sets")
    func addCreates() throws {
        let (editor, history) = makeEditor()
        fillNewWorkout(editor)

        let saved = try #require(editor.save())

        #expect(history.workouts.count == 1)
        #expect(history.workouts[0].id == saved.id)
        #expect(history.workouts[0].name == "Push")
        #expect(history.workouts[0].exercises[0].sets.allSatisfy { $0.isCompleted })
        #expect(editor.isFinished)
    }

    @Test("Saving twice adds one workout")
    func saveTwiceAddsOnce() {
        let (editor, history) = makeEditor()
        fillNewWorkout(editor)
        editor.save()
        editor.save()
        #expect(history.workouts.count == 1)
    }

    @Test("Editing updates the workout with the same id and keeps createdAt")
    func editUpdatesSameID() throws {
        let old = savedWorkout(at: now.addingTimeInterval(-86_400))
        let (editor, history) = makeEditor(editing: old, saved: [old])
        #expect(editor.title == "Edit Workout")
        editor.name = "Renamed"
        editor.notes = "felt good"

        let saved = try #require(editor.save())

        #expect(saved.id == old.id)
        #expect(saved.createdAt == old.createdAt)
        #expect(history.workouts.count == 1)
        #expect(history.workouts[0].name == "Renamed")
        #expect(history.workouts[0].notes == "felt good")
    }

    @Test("Cancel saves nothing, for a new and an existing workout")
    func cancelSavesNothing() {
        let (editor, history) = makeEditor()
        fillNewWorkout(editor)
        editor.cancel()
        #expect(history.workouts.isEmpty)
        #expect(editor.isFinished)
        #expect(editor.save() == nil)
        #expect(history.workouts.isEmpty)

        let old = savedWorkout(at: now.addingTimeInterval(-86_400))
        let (existing, history2) = makeEditor(editing: old, saved: [old])
        existing.name = "Changed"
        existing.cancel()
        #expect(history2.workouts[0].name == "Old")
    }

    @Test("The title says Add for a new workout")
    func titleForNew() {
        #expect(makeEditor().editor.title == "Add Workout")
    }

    // MARK: - Edge cases

    @Test("Saving with no exercises is refused")
    func zeroExercisesRefused() {
        let (editor, history) = makeEditor()
        editor.name = "Empty"
        #expect(!editor.canSave)
        #expect(editor.save() == nil)
        #expect(history.workouts.isEmpty)
        #expect(!editor.isFinished)
    }

    @Test("Saving without a name is refused")
    func blankNameRefused() {
        let (editor, history) = makeEditor()
        fillNewWorkout(editor)
        editor.name = "   "
        #expect(!editor.canSave)
        #expect(editor.save() == nil)
        #expect(history.workouts.isEmpty)
    }

    @Test("A date in the future is saved as now")
    func futureDateClamped() throws {
        let (editor, history) = makeEditor()
        fillNewWorkout(editor)
        editor.date = now.addingTimeInterval(5 * 86_400)

        let saved = try #require(editor.save())

        #expect(saved.completedAt == now)
        #expect(saved.createdAt == now)
        #expect(history.workouts[0].completedAt == now)
        #expect(saved.exercises[0].sets.allSatisfy { $0.completedAt == now })
    }

    @Test("Editing the date moves the workout in history order")
    func editedDateResorts() throws {
        let a = savedWorkout(name: "A", at: now.addingTimeInterval(-3 * 86_400))
        let b = savedWorkout(name: "B", at: now.addingTimeInterval(-2 * 86_400))
        let (editor, history) = makeEditor(editing: a, saved: [a, b])
        #expect(history.workouts.map(\.name) == ["B", "A"])

        editor.date = now.addingTimeInterval(-86_400)
        editor.save()

        #expect(history.workouts.map(\.name) == ["A", "B"])
        #expect(history.workouts[0].completedAt == now.addingTimeInterval(-86_400))
        #expect(history.workouts[0].startedAt == now.addingTimeInterval(-86_400 - editor.duration))
    }

    @Test("Exercises without sets are dropped and do not count toward saving")
    func exercisesWithoutSetsDropped() throws {
        let (editor, history) = makeEditor()
        editor.name = "Mixed"
        editor.exerciseEditor.addExercise(WorkoutExercise(exercise: TestData.squat, sets: [], orderIndex: 0))
        #expect(!editor.canSave)

        editor.exerciseEditor.addExerciseFromLibrary(TestData.benchPress)
        #expect(editor.canSave)

        let saved = try #require(editor.save())

        #expect(saved.exercises.map(\.exercise.name) == [TestData.benchPress.name])
        #expect(saved.exercises[0].orderIndex == 0)
        #expect(history.workouts[0].exercises.count == 1)
    }

    @Test("Sets left at their target are completed with the target reps")
    func untouchedSetsCompleted() throws {
        let (editor, _) = makeEditor()
        editor.name = "Defaults"
        editor.exerciseEditor.addExerciseFromLibrary(TestData.benchPress)

        let saved = try #require(editor.save())

        #expect(saved.exercises[0].sets.allSatisfy { $0.isCompleted && $0.actualReps == 10 })
    }
}
