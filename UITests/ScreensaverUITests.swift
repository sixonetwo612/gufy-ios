import XCTest

// The screensaver in the demo (-FakePlex): play a song, leave the screen alone for 3 seconds
// (demo launch arguments make it quick and pretend the phone charges), see the screensaver,
// tap it away and see the app again.
final class ScreensaverUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testScreensaverShowsAndTapHidesIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-ScreensaverAfterSeconds", "3", "-PretendCharging"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        let inBar = app.tabBars.buttons["Albums"]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons["Albums"].firstMatch.tap() }
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))

        // Leave it alone: the screensaver comes.
        let saver = element(app, "screensaver")
        XCTAssertTrue(saver.waitForExistence(timeout: 30))
        sleep(2)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "screensaver"
        shot.lifetime = .keepAlways
        add(shot)

        // A tap closes it and does nothing else.
        saver.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 10))
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "screensaver"))
        waitForExpectations(timeout: 10)
    }
}
