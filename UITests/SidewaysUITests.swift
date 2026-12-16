import XCTest

// Now Playing turns sideways with the phone; the rest of the app stays upright.
final class SidewaysUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Starts the demo library with extra launch arguments, plays a song and opens Now Playing.
    private func openNowPlaying(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        let inBar = app.tabBars.buttons["Albums"]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons["Albums"].firstMatch.tap() }
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        return app
    }

    private func isWide(_ app: XCUIApplication) -> Bool {
        let frame = app.windows.firstMatch.frame
        return frame.width > frame.height
    }

    // Waits up to a few seconds for the window to be wide (or tall).
    private func waitForShape(_ app: XCUIApplication, wide: Bool) -> Bool {
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if isWide(app) == wide { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return isWide(app) == wide
    }

    func testNowPlayingTurnsSidewaysAndBack() {
        let app = openNowPlaying()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitForShape(app, wide: true))
        XCTAssertTrue(element(app, "playPauseButton").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "playPauseButton").isHittable)
        XCTAssertTrue(element(app, "progressSlider").isHittable)
        attachScreenshot(named: "Now Playing sideways")
        // Close it: the app turns upright again although the phone is still on its side.
        element(app, "nowPlayingClose").tap()
        XCTAssertTrue(waitForShape(app, wide: false))
    }

    func testLibraryStaysUprightWhenPhoneIsSideways() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(isWide(app))
    }

    func testSettingOffKeepsNowPlayingUpright() {
        let app = openNowPlaying(extra: ["-np.sideways", "NO"])
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(isWide(app))
    }

    func testFlatNowPlaying() {
        _ = openNowPlaying(extra: ["-look.flat", "YES"])
        attachScreenshot(named: "Now Playing flat")
    }
}
