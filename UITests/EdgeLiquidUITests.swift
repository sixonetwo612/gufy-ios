import XCTest

// The liquid edge above the mini player, in the demo (-FakePlex, which makes up music levels so the edge
// moves without real sound; -EdgeVizLook turns a look on). Plays a song from an album list, takes
// screenshots while it moves and while the list slides under it, pauses, then checks the settings.
final class EdgeLiquidUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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

    func testEdgeMovesAboveTheMiniPlayer() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-EdgeVizLook", "milkLine"]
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

        // Playing: the edge bends above the bar, and the list is on screen under it.
        sleep(2)
        attachScreenshot(named: "40-edge-playing")
        usleep(180_000)
        attachScreenshot(named: "40b-edge-playing-later")

        // Scroll the list so it slides under the edge; taps still reach the bar.
        app.swipeUp()
        usleep(250_000)
        attachScreenshot(named: "41-edge-list-sliding")

        // Pause: the edge eases down and stops.
        let pause = app.buttons["miniPlayPause"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        pause.tap()
        sleep(3)
        attachScreenshot(named: "42-edge-paused-flat")
    }

    func testEdgeSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-EdgeVizLook", "silk"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let motion = element(app, "edgeVizMotionPicker")
        // Jump with Settings search to the FIRST of the three rows (strength, motion, colour): it lands at the top
        // of the list, so the other two are on screen under it. No swiping, which is slow on CI.
        let colour = element(app, "edgeVizColourPicker")
        jumpToSetting(app, search: "strength glow", resultId: "edge.strength")
        XCTAssertTrue(colour.waitForExistence(timeout: 20))
        XCTAssertTrue(motion.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "edgeVizStrength").exists)
        attachScreenshot(named: "43-edge-settings")
    }
}
