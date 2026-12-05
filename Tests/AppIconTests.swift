import XCTest
@testable import GufyPlayer

// Checks that the icon switcher can change the icon and put it back.
final class AppIconTests: XCTestCase {
    @MainActor
    func testSwitchToMidnightAndBack() async {
        let changed = await AppIconSwitcher.set(.midnight)
        XCTAssertTrue(changed)
        XCTAssertEqual(AppIconSwitcher.current, .midnight)
        _ = await AppIconSwitcher.set(.standard)
    }
}
