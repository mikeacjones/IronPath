import XCTest
@testable import IronPath

/// A screen that never receives an Equipment Load must fail in debug builds instead of
/// silently showing pounds. SwiftUI previews and these unit tests are exempt, so the check is
/// exercised here through its `enforced` switch.
final class EquipmentLoadEnvironmentTests: XCTestCase {
    func testUnsetDefaultFailsWhenEnforced() {
        #if DEBUG
        var failures: [String] = []
        let load = UnsetEquipmentLoad.value(failing: { failures.append($0) }, enforced: true)
        XCTAssertEqual(failures.count, 1)
        XCTAssertEqual(load.unit, .pounds)
        #endif
    }

    func testUnsetDefaultIsQuietWhenNotEnforced() {
        var failures: [String] = []
        let load = UnsetEquipmentLoad.value(failing: { failures.append($0) }, enforced: false)
        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(load.unit, .pounds)
    }

    func testUnitTestsAreExemptFromTheCheck() {
        XCTAssertFalse(UnsetEquipmentLoad.isEnforced)
    }
}
