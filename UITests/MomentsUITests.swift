import XCTest

// Fake library: the moments page opens from the launch flag.
final class MomentsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMomentsPageOpens() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "moments:list"]
        app.launch()
        let page = app.descendants(matching: .any).matching(identifier: "momentsPage").firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 60))
    }
}
