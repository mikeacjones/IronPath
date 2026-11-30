import XCTest
@testable import IronPath

final class WeightConverterTests: XCTestCase {
    func testFormatOmitsDecimalForWholeNumbers() {
        XCTAssertEqual(
            WeightConverter.format(45, unit: .pounds, includeUnit: false),
            "45"
        )
    }

    func testFormatPreservesSingleDecimalIncrement() {
        XCTAssertEqual(
            WeightConverter.format(42.5, unit: .pounds, includeUnit: false),
            "42.5"
        )
    }

    func testFormatPreservesTwoDecimalIncrement() {
        XCTAssertEqual(
            WeightConverter.format(11.25, unit: .kilograms, includeUnit: false),
            "11.25"
        )
    }

    func testParseReadsPlainAndGroupedUSInput() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(WeightConverter.parse("52.5", locale: us), 52.5)
        XCTAssertEqual(WeightConverter.parse("1,000", locale: us), 1000)
        XCTAssertEqual(WeightConverter.parse(" 135 ", locale: us), 135)
        XCTAssertNil(WeightConverter.parse("", locale: us))
        XCTAssertNil(WeightConverter.parse("abc", locale: us))
    }

    func testParseReadsCommaDecimalLocales() {
        let german = Locale(identifier: "de_DE")
        XCTAssertEqual(WeightConverter.parse("52,5", locale: german), 52.5)
        XCTAssertEqual(WeightConverter.parse("52.5", locale: german), 52.5)
    }

    func testFieldFormattingRoundTripsWithoutGrouping() {
        let text = WeightConverter.format(1002.5, unit: .pounds, includeUnit: false, usesGrouping: false)
        XCTAssertEqual(WeightConverter.parse(text), 1002.5)
    }
}
