import XCTest
@testable import GufyPlayer

final class QuickActionsTests: XCTestCase {
    // The four names in project.yml must be the ones the code understands.
    func testTypesMatchProjectList() {
        XCTAssertEqual(QuickActions.Action(rawValue: "xyz.gufy.player.continue"), .continuePlaying)
        XCTAssertEqual(QuickActions.Action(rawValue: "xyz.gufy.player.shuffle"), .shuffle)
        XCTAssertEqual(QuickActions.Action(rawValue: "xyz.gufy.player.search"), .search)
        XCTAssertEqual(QuickActions.Action(rawValue: "xyz.gufy.player.topmix"), .topMix)
        XCTAssertNil(QuickActions.Action(rawValue: "something.else"))
    }

    // An unknown type is ignored and starts nothing.
    @MainActor
    func testUnknownTypeIsIgnored() {
        let quick = QuickActions()
        quick.receive("not.ours")
        XCTAssertNil(quick.pending)
    }
}
