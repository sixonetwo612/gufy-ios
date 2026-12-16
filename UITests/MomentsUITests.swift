import XCTest

// Fake library: the moments page opens from the launch flag.
final class MomentsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMomentsPageOpens() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "moments:list"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let page = app.descendants(matching: .any).matching(identifier: "momentsPage").firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 60))
    }
}
