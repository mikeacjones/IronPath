import XCTest
@testable import IronPath

final class WeightFieldModelTests: XCTestCase {
    private func model(_ unit: WeightUnit = .pounds, locale: String = "en_US") -> WeightFieldModel {
        WeightFieldModel(load: EquipmentLoad(profile: .defaultProfile, unit: unit, locale: Locale(identifier: locale)))
    }

    func testEmptyTextClearsTheWeight() {
        XCTAssertEqual(model().edit(""), .accept(nil))
    }

    func testTypingADecimalPassesThroughItsIntermediateStates() {
        let model = model()
        XCTAssertEqual(model.edit("1"), .accept(1))
        XCTAssertEqual(model.edit("10"), .accept(10))
        XCTAssertEqual(model.edit("10."), .accept(10))
        XCTAssertEqual(model.edit("10.5"), .accept(10.5))
    }

    func testALoneSeparatorIsPendingNotRejected() {
        XCTAssertEqual(model().edit("."), .accept(nil))
        XCTAssertEqual(model(.kilograms, locale: "de_DE").edit(","), .accept(nil))
    }

    func testCommaDecimalLocaleReadsCommaAndRefusesPoint() {
        let model = model(.kilograms, locale: "de_DE")
        XCTAssertEqual(model.edit("102,5"), .accept(102.5))
        XCTAssertEqual(model.edit("102.5"), .reject)
    }

    func testAppendingADigitDoesNotReflowTheText() {
        // '100' then '5' once became '1,005' live and broke further typing
        let model = model()
        XCTAssertEqual(model.text(for: 100), "100")
        XCTAssertEqual(model.edit("1005"), .accept(1005))
        XCTAssertEqual(model.text(for: 1005), "1005")
        XCTAssertEqual(model.text(for: 1005.5), "1005.5")
    }

    func testGroupingSeparatorsAreRefused() {
        XCTAssertEqual(model().edit("1,005"), .reject)
        XCTAssertEqual(model(.kilograms, locale: "de_DE").edit("1.005"), .reject)
    }

    func testNegativeAndGarbageTextIsRefused() {
        let model = model()
        for text in ["-5", "-5e3", "5e3", "1e3", "abc", "5 0", "5..5", "1.2.3", "inf", "nan", "+5", "٣"] {
            XCTAssertEqual(model.edit(text), .reject, text)
        }
    }

    func testNilWeightShowsAnEmptyField() {
        XCTAssertEqual(model().text(for: nil), "")
    }

    func testTextForAWeightReadsBackAsTheSameWeight() {
        for locale in ["en_US", "de_DE", "fr_FR"] {
            let model = model(.kilograms, locale: locale)
            for weight in [0, 2.5, 42.5, 100, 1005.25] {
                XCTAssertEqual(model.edit(model.text(for: weight)), .accept(weight), "\(weight) in \(locale)")
            }
        }
    }
}
