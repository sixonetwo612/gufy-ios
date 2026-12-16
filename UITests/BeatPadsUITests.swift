import XCTest

// The beat pads in the demo (-FakePlex): open from Now Playing > More, loop on and off, jump a bar.
final class BeatPadsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    func testPadsLoopAndJump() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))

        app.buttons["moreButton"].firstMatch.tap()
        let button = element(app, "beatPadsButton")
        if !button.waitForExistence(timeout: 10) { app.swipeUp() }
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(element(app, "beatPadsSheet").waitForExistence(timeout: 15))

        let loop = element(app, "padLoop")
        XCTAssertTrue(loop.waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "beat-pads"; shot.lifetime = .keepAlways; add(shot)
        // The grid loads in a moment; the pad is enabled once it is there.
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: loop)
        waitForExpectations(timeout: 15)

        loop.tap()
        let looping = NSPredicate(format: "label == %@", "Looping")
        expectation(for: looping, evaluatedWith: loop)
        waitForExpectations(timeout: 10)

        loop.tap()
        let idle = NSPredicate(format: "label == %@", "Loop bar")
        expectation(for: idle, evaluatedWith: loop)
        waitForExpectations(timeout: 10)

        element(app, "padNextBar").tap()
        XCTAssertTrue(element(app, "beatPadsSheet").exists)

        app.swipeDown()
    }
}
