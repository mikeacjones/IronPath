import Foundation
import Testing
@testable import IronPath

// MARK: - Fixtures

private func profile(
    unit: WeightUnit = .pounds,
    kettlebells: [Double]? = nil
) -> GymProfile {
    var profile = GymProfile.blank(
        name: "KB Gym", icon: "dumbbell.fill", unit: unit,
        equipment: [.kettlebells], machines: []
    )
    profile.availableKettlebells = kettlebells
    return profile
}

private func load(_ profile: GymProfile, unit: WeightUnit? = nil) -> EquipmentLoad {
    EquipmentLoad(profile: profile, unit: unit ?? profile.preferredWeightUnit, locale: Locale(identifier: "en_US"))
}

// MARK: - Decoding

struct KettlebellDecodingTests {
    @Test func oldProfileJSONWithoutKettlebellsDecodesAsNotConfigured() throws {
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(profile())) as? [String: Any]
        )
        object.removeValue(forKey: "availableKettlebells")
        let data = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(GymProfile.self, from: data)

        #expect(decoded.availableKettlebells == nil)
    }

    @Test func configuredKettlebellsRoundTrip() throws {
        let original = profile(kettlebells: [6, 12, 18])
        let decoded = try JSONDecoder().decode(GymProfile.self, from: JSONEncoder().encode(original))
        #expect(decoded.availableKettlebells == [6, 12, 18])
    }
}

// MARK: - Equipment Load

struct KettlebellEquipmentLoadTests {
    @Test func configuredListIsUsed() {
        let station = load(profile(kettlebells: [9, 18, 27])).on(.kettlebells)

        #expect(station.isConstrained)
        #expect(station.isLoadable(18))
        #expect(!station.isLoadable(20))
        #expect(station.nearest(to: 13) == 9)
        #expect(station.nearest(to: 14) == 18)
        #expect(station.next(above: 18) == 27)
        #expect(station.next(above: 27) == nil)
        #expect(station.next(below: 18) == 9)
        #expect(station.next(below: 9) == nil)
    }

    @Test func notConfiguredFallsBackToTheStandardSet() {
        let station = load(profile()).on(.kettlebells)
        #expect(station.isLoadable(35))
        #expect(!station.isLoadable(36))
        #expect(station.nearest(to: 22) == 20)

        let kilograms = load(profile(unit: .kilograms)).on(.kettlebells)
        #expect(kilograms.isLoadable(16))
        #expect(kilograms.nearest(to: 18) == 16)
    }

    @Test func emptyListMeansNotConfigured() {
        let station = load(profile(kettlebells: [])).on(.kettlebells)
        #expect(station.isConstrained)
        #expect(station.isLoadable(35))
    }

    @Test func configuredListInProfileUnitIsConvertedForAnotherUnitInEffect() {
        // 20 kg is about 44.09 lbs; the profile's list is converted, not replaced.
        let station = load(profile(unit: .kilograms, kettlebells: [20]), unit: .pounds).on(.kettlebells)
        #expect(abs(station.nearest(to: 100) - 44.09) < 0.01)
    }

    @Test func promptSummaryListsTheConfiguredKettlebells() {
        let summary = load(profile(kettlebells: [9, 18])).promptEquipmentSummary()
        #expect(summary.contains("Kettlebells: 9, 18"))
    }

    @Test func promptSummaryListsTheStandardSetWhenNotConfigured() {
        let summary = load(profile()).promptEquipmentSummary()
        #expect(summary.contains("Kettlebells: 5, 10, 15"))
    }
}

// MARK: - Unit conversion

struct KettlebellConversionTests {
    @Test func standardSetMapsToTheTargetUnitsStandardSet() {
        var gym = profile(unit: .pounds, kettlebells: GymProfile.standardKettlebells(for: .pounds))
        EquipmentLoad.convertEquipment(in: &gym, to: .kilograms)
        #expect(gym.availableKettlebells == GymProfile.standardKettlebells(for: .kilograms))

        EquipmentLoad.convertEquipment(in: &gym, to: .pounds)
        #expect(gym.availableKettlebells == GymProfile.standardKettlebells(for: .pounds))
    }

    @Test func customListIsConvertedAndRounded() {
        var gym = profile(unit: .kilograms, kettlebells: [10, 20])
        EquipmentLoad.convertEquipment(in: &gym, to: .pounds)
        // 22.05 and 44.09 lbs round to the nearest 2.5.
        #expect(gym.availableKettlebells == [22.5, 45])
    }

    @Test func convertedListDropsDuplicatesAndStaysSorted() {
        var gym = profile(unit: .pounds, kettlebells: [26, 25, 100])
        EquipmentLoad.convertEquipment(in: &gym, to: .kilograms)
        #expect(gym.availableKettlebells == [11.25, 45])
    }

    @Test func notConfiguredStaysNotConfigured() {
        var gym = profile()
        EquipmentLoad.convertEquipment(in: &gym, to: .kilograms)
        #expect(gym.availableKettlebells == nil)
    }
}

// MARK: - GymProfiles saving

@MainActor
struct KettlebellSavingTests {
    @Test func editingKettlebellsSavesOnce() throws {
        let storage = InMemoryGymProfileStorage()
        let gym = GymProfiles(storage: storage)

        gym.active.availableKettlebells = [8, 16]
        #expect(storage.profileSaveCount == 1)
        gym.active.availableKettlebells = [8, 16]
        #expect(storage.profileSaveCount == 1)

        let stored = try JSONDecoder().decode([GymProfile].self, from: #require(storage.stored.profiles))
        #expect(stored[0].availableKettlebells == [8, 16])
    }
}

// MARK: - Editor validation

struct KettlebellListEditorTests {
    private func editor(_ configured: [Double]? = nil, unit: WeightUnit = .pounds) -> KettlebellListEditor {
        KettlebellListEditor(configured: configured, unit: unit)
    }

    @Test func startsFromTheStandardSetAndStoresNothing() {
        let editor = editor()
        #expect(editor.weights == GymProfile.standardKettlebells(for: .pounds))
        #expect(editor.profileValue == nil)
    }

    @Test func addingKeepsTheListSortedAndStoresIt() {
        var editor = editor([10, 30])
        #expect(editor.add(20) == nil)
        #expect(editor.weights == [10, 20, 30])
        #expect(editor.profileValue == [10, 20, 30])
    }

    @Test func rejectsDuplicates() {
        var editor = editor([10, 30])
        #expect(editor.add(30) == .duplicate)
        #expect(editor.add(30.001) == .duplicate)
        #expect(editor.weights == [10, 30])
    }

    @Test func rejectsZeroNegativeAndGarbage() {
        var editor = editor([10])
        #expect(editor.add(nil) == .notAWeight)
        #expect(editor.add(0) == .notAWeight)
        #expect(editor.add(0.001) == .notAWeight)
        #expect(editor.add(-5) == .notAWeight)
        #expect(editor.add(.nan) == .notAWeight)
        #expect(editor.add(.infinity) == .notAWeight)
        #expect(editor.weights == [10])
    }

    @Test func rejectsAbsurdWeights() {
        var pounds = editor([10])
        #expect(pounds.add(440) == nil)
        #expect(pounds.add(441) == .tooHeavy)
        #expect(pounds.add(1e12) == .tooHeavy)

        var kilograms = editor([10], unit: .kilograms)
        #expect(kilograms.add(200) == nil)
        #expect(kilograms.add(200.5) == .tooHeavy)
    }

    @Test func rejectsATooLongList() {
        var editor = editor([1])
        for weight in 2...KettlebellListEditor.maximumCount { #expect(editor.add(Double(weight)) == nil) }
        #expect(editor.add(99) == .tooMany)
    }

    @Test func removingEveryKettlebellRestoresTheStandardSet() {
        var editor = editor([10, 20])
        editor.remove(10)
        #expect(editor.weights == [20])
        editor.remove(20)
        #expect(editor.weights == GymProfile.standardKettlebells(for: .pounds))
        #expect(editor.profileValue == nil)
    }

    @Test func storedGarbageIsCleanedWhenLoaded() {
        let editor = editor([20, 10, 10, -3, 0, 9999, .nan])
        #expect(editor.weights == [10, 20])
    }

    @Test func explicitStandardSetStoresNothing() {
        var editor = editor([10])
        editor.resetToStandard()
        #expect(editor.profileValue == nil)
    }
}
