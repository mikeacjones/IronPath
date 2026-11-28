import Foundation
import Testing
@testable import IronPath

// MARK: - Fixtures

@MainActor
private func makeGym(
    _ profiles: [GymProfile] = [],
    active: UUID? = nil
) -> (gym: GymProfiles, storage: InMemoryGymProfileStorage) {
    let storage = profiles.isEmpty
        ? InMemoryGymProfileStorage()
        : InMemoryGymProfileStorage(profiles: profiles, activeProfileID: active)
    return (GymProfiles(storage: storage), storage)
}

private func profile(_ name: String, unit: WeightUnit = .pounds) -> GymProfile {
    .blank(name: name, icon: "dumbbell.fill", unit: unit, equipment: [.barbell, .dumbbells], machines: [])
}

@MainActor
private func storedProfiles(_ storage: InMemoryGymProfileStorage) throws -> [GymProfile] {
    try JSONDecoder().decode([GymProfile].self, from: #require(storage.stored.profiles))
}

// MARK: - Loading

@MainActor
@Suite("GymProfiles loading")
struct GymProfilesLoadingTests {
    @Test func nothingStoredHoldsOneDefaultProfileAndSavesNothing() {
        let (gym, storage) = makeGym()
        #expect(gym.all.count == 1)
        #expect(gym.active.id == gym.all[0].id)
        #expect(gym.activeID == gym.all[0].id)
        #expect(!gym.canDelete)
        #expect(storage.profileSaveCount == 0)
        #expect(storage.activeProfileIDSaveCount == 0)
        #expect(storage.stored.profiles == nil)
    }

    @Test func loadingStoredProfilesSavesNothing() {
        let a = profile("A"), b = profile("B")
        let (gym, storage) = makeGym([a, b], active: b.id)
        #expect(gym.all == [a, b])
        #expect(gym.active == b)
        #expect(storage.profileSaveCount == 0)
        #expect(storage.activeProfileIDSaveCount == 0)
    }

    @Test func unknownStoredActiveIDFallsBackToFirstProfile() {
        let a = profile("A"), b = profile("B")
        let (gym, _) = makeGym([a, b], active: UUID())
        #expect(gym.activeID == a.id)
    }

    @Test func undecodableStoredDataIsKeptUntilTheFirstEdit() throws {
        let garbage = Data("not json".utf8)
        let storage = InMemoryGymProfileStorage(profiles: garbage)
        let gym = GymProfiles(storage: storage)

        #expect(gym.all.count == 1)
        #expect(storage.profileSaveCount == 0)
        #expect(storage.stored.profiles == garbage)

        gym.active.name = "Edited"
        #expect(storage.profileSaveCount == 1)
        #expect(try storedProfiles(storage).map(\.name) == ["Edited"])
    }

    @Test func emptyStoredListIsTreatedAsUndecodable() {
        let storage = InMemoryGymProfileStorage(profiles: Data("[]".utf8))
        let gym = GymProfiles(storage: storage)
        #expect(gym.all.count == 1)
        #expect(storage.profileSaveCount == 0)
    }

    @Test func legacyPlateFormatsDecode() throws {
        // Older builds stored plates as bare weights rather than {weight, count}.
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(profile("Old"))) as? [String: Any]
        )
        object["defaultAvailablePlates"] = [45.0, 25.0, 2.5]
        object["exercisePlateConfigs"] = ["Squat": [45.0, 10.0]]
        let legacy = try JSONSerialization.data(withJSONObject: [object])

        let gym = GymProfiles(storage: InMemoryGymProfileStorage(profiles: legacy))

        #expect(gym.active.defaultAvailablePlates == [45, 25, 2.5].map { AvailablePlate(weight: $0) })
        #expect(gym.active.exercisePlateConfigs["Squat"] == [45, 10].map { AvailablePlate(weight: $0) })
        #expect(gym.active.name == "Old")
    }
}

// MARK: - Editing

@MainActor
@Suite("GymProfiles editing")
struct GymProfilesEditingTests {
    @Test func eachFieldEditSavesOnce() throws {
        let (gym, storage) = makeGym()

        gym.active.dumbbellIncrement = 2.5
        #expect(storage.profileSaveCount == 1)
        gym.active.selectedBarWeight = 35
        #expect(storage.profileSaveCount == 2)
        gym.active.availableDumbbells = [10, 20]
        #expect(storage.profileSaveCount == 3)

        let stored = try storedProfiles(storage)
        #expect(stored[0].dumbbellIncrement == 2.5)
        #expect(stored[0].selectedBarWeight == 35)
        #expect(stored[0].availableDumbbells == [10, 20])
        #expect(storage.activeProfileIDSaveCount == 0)
    }

    @Test func editWithoutChangeSavesNothing() {
        let (gym, storage) = makeGym()

        gym.active.dumbbellIncrement = gym.active.dumbbellIncrement
        gym.update(gym.active)
        gym.active[exercise: "Squat"].isSingleSided = false
        gym.active[exercise: "Squat"].plates = nil

        #expect(storage.profileSaveCount == 0)
    }

    @Test func exerciseSubscriptRoundTrips() {
        let (gym, _) = makeGym()
        let plates = [AvailablePlate(weight: 45, count: 2)]
        let cable = CableMachineConfig.defaultConfig

        gym.active[exercise: "Squat"].plates = plates
        gym.active[exercise: "Squat"].cable = cable
        gym.active[exercise: "Squat"].machineWeight = 25
        gym.active[exercise: "Squat"].isSingleSided = true

        let equipment = gym.active[exercise: "Squat"]
        #expect(equipment == ExerciseEquipment(plates: plates, cable: cable, machineWeight: 25, isSingleSided: true))
        #expect(gym.active.plates(for: "Squat") == plates)
        #expect(gym.active.cableConfig(for: "Squat") == cable)
        #expect(gym.active.plates(for: "Row") == gym.active.defaultAvailablePlates)
        #expect(gym.active[exercise: "Row"] == ExerciseEquipment(plates: nil, cable: nil, machineWeight: nil, isSingleSided: false))
    }

    @Test func exerciseSubscriptRemovesEntriesOnNilOrFalse() {
        let (gym, storage) = makeGym()
        gym.active[exercise: "Squat"].plates = [AvailablePlate(weight: 45)]
        gym.active[exercise: "Squat"].cable = .defaultConfig
        gym.active[exercise: "Squat"].machineWeight = 25
        gym.active[exercise: "Squat"].isSingleSided = true
        let saves = storage.profileSaveCount

        gym.active[exercise: "Squat"].plates = nil
        gym.active[exercise: "Squat"].cable = nil
        gym.active[exercise: "Squat"].machineWeight = nil
        gym.active[exercise: "Squat"].isSingleSided = false

        #expect(storage.profileSaveCount == saves + 4)
        #expect(gym.active.exercisePlateConfigs.isEmpty)
        #expect(gym.active.cableMachineConfigs.isEmpty)
        #expect(gym.active.exerciseMachineWeights.isEmpty)
        #expect(gym.active.exerciseSingleSided.isEmpty)
    }

    @Test func barWeightHidesTheCustomTag() {
        var p = profile("A")
        p.selectedBarWeight = 35
        p.customBarWeight = 33
        #expect(p.barWeight == 35)
        p.selectedBarWeight = GymProfile.customBarWeightTag
        #expect(p.barWeight == 33)
    }

    @Test func profilesWithEqualIdButDifferentFieldsAreNotEqual() {
        let a = profile("A")
        var changed = a
        changed.name = "Other"
        #expect(a != changed)
        #expect(a == a)
    }
}

// MARK: - List operations

@MainActor
@Suite("GymProfiles list")
struct GymProfilesListTests {
    @Test func addAppendsWithoutSwitching() throws {
        let (gym, storage) = makeGym()
        let first = gym.activeID
        let added = profile("Hotel")

        gym.add(added)

        #expect(gym.all.count == 2)
        #expect(gym.activeID == first)
        #expect(gym.canDelete)
        #expect(storage.profileSaveCount == 1)
        #expect(storage.activeProfileIDSaveCount == 0)
        #expect(try storedProfiles(storage).last == added)

        gym.add(added)
        #expect(gym.all.count == 2)
        #expect(storage.profileSaveCount == 1)
    }

    @Test func updateReplacesAnyProfileById() throws {
        let a = profile("A"), b = profile("B")
        let (gym, storage) = makeGym([a, b], active: a.id)
        var renamed = b
        renamed.name = "B2"

        gym.update(renamed)

        #expect(gym.all[1].name == "B2")
        #expect(gym.activeID == a.id)
        #expect(storage.profileSaveCount == 1)
        #expect(try storedProfiles(storage)[1].name == "B2")

        gym.update(profile("Unknown"))
        #expect(gym.all.count == 2)
        #expect(storage.profileSaveCount == 1)
    }

    @Test func switchChangesActiveAndSavesTheID() {
        let a = profile("A"), b = profile("B")
        let (gym, storage) = makeGym([a, b], active: a.id)

        gym.switchTo(id: b.id)
        #expect(gym.active == b)
        #expect(storage.stored.activeProfileID == b.id)
        #expect(storage.activeProfileIDSaveCount == 1)
        #expect(storage.profileSaveCount == 0)

        gym.switchTo(id: b.id)
        gym.switchTo(id: UUID())
        #expect(gym.activeID == b.id)
        #expect(storage.activeProfileIDSaveCount == 1)
    }

    @Test func editsAfterSwitchingApplyToTheNewActiveProfile() {
        let a = profile("A"), b = profile("B")
        let (gym, _) = makeGym([a, b], active: a.id)

        gym.switchTo(id: b.id)
        gym.active.dumbbellIncrement = 10

        #expect(gym.all[0] == a)
        #expect(gym.all[1].dumbbellIncrement == 10)
    }

    @Test func deleteRemovesAndRefusesTheLastProfile() {
        let a = profile("A"), b = profile("B")
        let (gym, storage) = makeGym([a, b], active: a.id)

        #expect(gym.delete(id: b.id))
        #expect(gym.all == [a])
        #expect(storage.profileSaveCount == 1)
        #expect(storage.activeProfileIDSaveCount == 0)

        #expect(!gym.delete(id: a.id))
        #expect(gym.all == [a])
        #expect(storage.profileSaveCount == 1)
    }

    @Test func deletingTheActiveProfileActivatesTheFirstRemaining() {
        let a = profile("A"), b = profile("B"), c = profile("C")
        let (gym, storage) = makeGym([a, b, c], active: b.id)

        #expect(gym.delete(id: b.id))

        #expect(gym.activeID == a.id)
        #expect(storage.profileSaveCount == 1)
        #expect(storage.activeProfileIDSaveCount == 1)
        #expect(storage.stored.activeProfileID == a.id)
    }

    @Test func deleteOfUnknownIDChangesNothing() {
        let (gym, storage) = makeGym([profile("A"), profile("B")])
        #expect(!gym.delete(id: UUID()))
        #expect(gym.all.count == 2)
        #expect(storage.profileSaveCount == 0)
    }
}

// MARK: - Remote changes

@MainActor
@Suite("GymProfiles remote changes")
struct GymProfilesRemoteTests {
    @Test func remoteChangeReplacesProfilesWithoutSavingBack() {
        let a = profile("A")
        let (gym, storage) = makeGym([a], active: a.id)
        let b = profile("B"), c = profile("C")

        storage.simulateRemoteChange(profiles: [b, c], activeProfileID: c.id)

        #expect(gym.all == [b, c])
        #expect(gym.activeID == c.id)
        #expect(storage.profileSaveCount == 0)
        #expect(storage.activeProfileIDSaveCount == 0)
    }

    @Test func remoteChangeKeepsCurrentActiveWhenStoredIDIsMissing() {
        let a = profile("A"), b = profile("B")
        let (gym, storage) = makeGym([a, b], active: b.id)

        storage.simulateRemoteChange(profiles: [a, b], activeProfileID: UUID())
        #expect(gym.activeID == b.id)
    }

    @Test func remoteChangeFallsBackToFirstWhenActiveProfileIsGone() {
        let a = profile("A"), b = profile("B")
        let (gym, storage) = makeGym([a], active: a.id)

        storage.simulateRemoteChange(profiles: [b], activeProfileID: nil)

        #expect(gym.all == [b])
        #expect(gym.activeID == b.id)
    }

    @Test func undecodableRemoteDataLeavesMemoryUntouched() {
        let a = profile("A")
        let (gym, storage) = makeGym([a], active: a.id)

        storage.simulateRemoteChange(profiles: Data("garbage".utf8), activeProfileID: a.id)

        #expect(gym.all == [a])
        #expect(storage.profileSaveCount == 0)
    }

    @Test func remoteActiveIDAloneSwitchesProfile() {
        let a = profile("A"), b = profile("B")
        let (gym, storage) = makeGym([a, b], active: a.id)

        storage.simulateRemoteChange(profiles: nil as Data?, activeProfileID: b.id)

        #expect(gym.all == [a, b])
        #expect(gym.activeID == b.id)
    }
}

// MARK: - Equipment Load following the profiles

@MainActor
@Suite("GymProfiles equipment load")
struct GymProfilesEquipmentLoadTests {
    @Test func equipmentLoadFollowsEditsSwitchesAndRemoteChanges() {
        var lbs = profile("Lbs")
        lbs.selectedBarWeight = 45
        let kg = profile("Kg", unit: .kilograms)
        let (gym, storage) = makeGym([lbs, kg], active: lbs.id)

        #expect(gym.equipmentLoad(workout: nil).unit == .pounds)
        #expect(gym.equipmentLoad(workout: nil).on(.barbell).baseWeight == 45)

        gym.active.selectedBarWeight = 35
        #expect(gym.equipmentLoad(workout: nil).on(.barbell).baseWeight == 35)

        gym.switchTo(id: kg.id)
        #expect(gym.equipmentLoad(workout: nil).unit == .kilograms)

        var remote = kg
        remote.selectedBarWeight = 15
        storage.simulateRemoteChange(profiles: [lbs, remote], activeProfileID: kg.id)
        #expect(gym.equipmentLoad(workout: nil).on(.barbell).baseWeight == 15)
    }

    @Test func workoutUnitOverridesTheProfileUnit() {
        let (gym, _) = makeGym([profile("Lbs")])
        let workout = Workout(name: "W", exercises: [], weightUnit: .kilograms)
        #expect(gym.equipmentLoad(workout: workout).unit == .kilograms)
    }
}
