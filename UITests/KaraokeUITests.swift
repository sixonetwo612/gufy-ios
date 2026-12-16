import XCTest

// Karaoke in the demo (-FakePlex): the sheet opens from Now Playing, choosing Karaoke says "On".
final class KaraokeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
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

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    func testKaraokeOn() {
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
        let button = element(app, "karaokeButton")
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(element(app, "karaokeMode").waitForExistence(timeout: 15))

        app.buttons["Karaoke"].firstMatch.tap()
        let status = element(app, "karaokeStatus")
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        let on = NSPredicate(format: "label == %@", "On")
        expectation(for: on, evaluatedWith: status)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(element(app, "karaokeVoiceLevel").waitForExistence(timeout: 5))
        attachScreenshot(named: "karaoke")
    }
}
