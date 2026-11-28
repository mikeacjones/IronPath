import XCTest
@testable import IronPath

/// Formatting and reading of weights, which Equipment Load owns.
final class WeightConverterTests: XCTestCase {
    private func load(_ unit: WeightUnit, locale: String = "en_US") -> EquipmentLoad {
        EquipmentLoad(profile: .defaultProfile, unit: unit, locale: Locale(identifier: locale))
    }

    func testTextOmitsDecimalForWholeNumbers() {
        XCTAssertEqual(load(.pounds).text(45, showingUnit: false), "45")
    }

    func testTextPreservesSingleDecimalIncrement() {
        XCTAssertEqual(load(.pounds).text(42.5, showingUnit: false), "42.5")
    }

    func testTextPreservesTwoDecimalIncrement() {
        XCTAssertEqual(load(.kilograms).text(11.25, showingUnit: false), "11.25")
    }

    func testTextShowsUnitWithSpace() {
        XCTAssertEqual(load(.pounds).text(245), "245 lbs")
        XCTAssertEqual(load(.kilograms).text(102.5), "102.5 kg")
    }

    func testTextUsesDeviceDecimalSeparator() {
        XCTAssertEqual(load(.kilograms, locale: "de_DE").text(102.5, showingUnit: false), "102,5")
    }

    func testEditableTextHasNoGrouping() {
        XCTAssertEqual(load(.pounds).text(1005, showingUnit: false), "1,005")
        XCTAssertEqual(load(.pounds).editableText(1005), "1005")
        XCTAssertEqual(load(.kilograms, locale: "de_DE").editableText(1005.5), "1005,5")
    }

    func testVolumeStyle() {
        XCTAssertEqual(load(.pounds).volume(950), "950 lbs")
        XCTAssertEqual(load(.pounds).volume(12_500), "12.5K lbs")
        XCTAssertEqual(load(.kilograms).volume(1_200_000, showingUnit: false), "1.2M")
    }

    func testPromptTextIgnoresDeviceLocale() {
        XCTAssertEqual(load(.kilograms, locale: "de_DE").promptText(102.5), "102.5")
        XCTAssertEqual(load(.pounds, locale: "de_DE").promptText(1005), "1005")
    }

    func testReadAcceptsDeviceDecimalSeparator() {
        XCTAssertEqual(load(.kilograms, locale: "de_DE").weight(from: "102,5"), 102.5)
        XCTAssertEqual(load(.pounds).weight(from: "102.5"), 102.5)
    }

    func testReadRejectsNegativeAndGarbage() {
        let load = load(.pounds)
        XCTAssertNil(load.weight(from: "-5"))
        XCTAssertNil(load.weight(from: "-5e3"))
        XCTAssertNil(load.weight(from: "abc"))
        XCTAssertNil(load.weight(from: ""))
    }

    func testDecimalRoundTripsInACommaLocale() {
        let load = load(.kilograms, locale: "de_DE")
        for weight in [42.5, 102.5, 1005.25, 100] {
            XCTAssertEqual(load.weight(from: load.editableText(weight)), weight)
            XCTAssertEqual(load.weight(from: load.text(weight, showingUnit: false)), weight)
        }
    }

    func testBarWeightPresetsFollowTheUnit() {
        XCTAssertEqual(GymProfile.barWeightPresets(for: .pounds), [0, 20, 35, 45])
        XCTAssertEqual(GymProfile.barWeightPresets(for: .kilograms), [0, 10, 15, 20])
        XCTAssertTrue(GymProfile.barWeightPresets(for: .pounds).contains(GymProfile.defaultBarWeight(for: .pounds)))
        XCTAssertTrue(GymProfile.barWeightPresets(for: .kilograms).contains(GymProfile.defaultBarWeight(for: .kilograms)))
    }
}
