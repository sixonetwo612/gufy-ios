import XCTest
@testable import GufyPlayer

final class SharedContainerTests: XCTestCase {
    private let base = SharedContainer.defaultGroupID

    func testSingleGroup() {
        XCTAssertEqual(SharedContainer.groupID(info: ["ALTAppGroups": ["group.xyz.gufy.player.ABCDE12345"]]),
                       "group.xyz.gufy.player.ABCDE12345")
    }

    func testPrefersOurGroup() {
        XCTAssertEqual(SharedContainer.groupID(info: ["ALTAppGroups": ["group.other.X", "group.xyz.gufy.player.T1"]]),
                       "group.xyz.gufy.player.T1")
    }

    func testFallsBackToFirst() {
        XCTAssertEqual(SharedContainer.groupID(info: ["ALTAppGroups": ["group.other.X"]]), "group.other.X")
    }

    func testDefaults() {
        XCTAssertEqual(SharedContainer.groupID(info: ["ALTAppGroups": [String]()]), base)
        XCTAssertEqual(SharedContainer.groupID(info: ["ALTAppGroups": "oops"]), base)
        XCTAssertEqual(SharedContainer.groupID(info: nil), base)
    }

    func testLaunchLine() {
        XCTAssertTrue(SharedContainer.launchLogLine().contains("container=none"))
    }
}
