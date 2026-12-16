import XCTest

// Batch 9d: Home shows the daily "Rediscover" card (a fixed pick with -FakeRediscovery).
final class RediscoveryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testRediscoveryShelfOnHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeRediscovery"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        // The shelf may be below the first screen: scroll until it shows.
        var tries = 0
        while !element(app, "rediscoveryShelf").exists && tries < 6 {
            if element(app, "rediscoveryShelf").waitForExistence(timeout: 3) { break }
            app.swipeUp(); tries += 1
        }
        XCTAssertTrue(element(app, "rediscoveryShelf").exists)
        XCTAssertTrue(element(app, "rediscoveryPlay").exists)
        XCTAssertTrue(element(app, "rediscoveryShare").exists)
    }
}
