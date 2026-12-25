import XCTest

// The AR album shelf in the demo (-FakePlex): opens from the Albums page in its no-AR form and closes.
final class ARShelfUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons[name].firstMatch.tap() }
    }

    func testOpenShelfInFakeMode() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        XCTAssertTrue(element(app, "albumCell").waitForExistence(timeout: 30))

        let open = element(app, "arShelfButton")
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()

        XCTAssertTrue(element(app, "arShelfView").waitForExistence(timeout: 10))
        let status = element(app, "arShelfStatus")
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("albums"), "status was: \(status.label)")

        element(app, "arShelfClose").tap()
        XCTAssertTrue(element(app, "arShelfButton").waitForExistence(timeout: 10))
    }
}
