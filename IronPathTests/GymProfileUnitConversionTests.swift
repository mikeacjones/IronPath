import XCTest
@testable import IronPath

@MainActor
final class GymProfileUnitConversionTests: XCTestCase {
    func testConvertEquipmentWeightsMigratesPoundsProfileToKilograms() {
        var profile = GymProfile(
            name: "Pounds Gym",
            availableEquipment: [.barbell, .dumbbells, .cables],
            preferredWeightUnit: .pounds,
            defaultCableConfig: .defaultConfig,
            dumbbellIncrement: 5,
            dumbbellMinWeight: 5,
            dumbbellMaxWeight: 120,
            defaultAvailablePlates: [AvailablePlate(weight: 45), AvailablePlate(weight: 2.5)],
            selectedBarWeight: 45
        )

        profile.convertEquipmentWeights(from: .pounds, to: .kilograms)

        XCTAssertEqual(profile.preferredWeightUnit, .kilograms)
        XCTAssertEqual(profile.selectedBarWeight, 20)
        XCTAssertEqual(profile.defaultCableConfig.plateTiers.first?.plateWeight, 2.5)
        XCTAssertEqual(profile.dumbbellIncrement, 2.5)
        XCTAssertEqual(profile.dumbbellMaxWeight, 55)
        XCTAssertEqual(profile.defaultAvailablePlates.map(\.weight), [20, 1.25])
    }

    func testKilogramDefaultsUseKilogramEquipmentValues() {
        XCTAssertEqual(GymProfile.defaultBarWeight(for: .kilograms), 20)
        XCTAssertEqual(GymProfile.defaultDumbbellIncrement(for: .kilograms), 2.5)
        XCTAssertEqual(GymProfile.defaultDumbbellMinWeight(for: .kilograms), 2.5)
        XCTAssertEqual(GymProfile.defaultDumbbellMaxWeight(for: .kilograms), 50)
        XCTAssertEqual(CableMachineConfig.defaultConfigForUnit(.kilograms).plateTiers.first?.plateWeight, 2.5)
    }

    func testOldProfilesWithCablesGainNewMachineTypes() throws {
        var profile = GymProfile(name: "Old", availableEquipment: [.cables, .dumbbells], defaultCableConfig: .defaultConfig)
        profile.availableMachines = [.pecDeck]
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as! [String: Any]
        json.removeValue(forKey: "machineCatalogVersion")

        let decoded = try JSONDecoder().decode(GymProfile.self, from: JSONSerialization.data(withJSONObject: json))

        XCTAssertTrue(decoded.availableMachines.isSuperset(of: SpecificMachine.addedInCatalogV2))
        XCTAssertTrue(decoded.availableMachines.contains(.pecDeck))
    }

    func testCurrentProfilesKeepTheirMachineSelection() throws {
        var profile = GymProfile(name: "New", availableEquipment: [.cables], defaultCableConfig: .defaultConfig)
        profile.availableMachines = []
        let decoded = try JSONDecoder().decode(GymProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertTrue(decoded.availableMachines.isEmpty)
    }
}
