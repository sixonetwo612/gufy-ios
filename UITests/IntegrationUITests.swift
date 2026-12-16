import XCTest

// Screenshots for the "built into the iPhone" work: the player with the AirPlay button,
// the large widget in Settings > Widget preview and the share menu.
final class IntegrationUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openNowPlaying() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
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
        let mini = app.buttons["miniPlayerOpen"].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 30))
        mini.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        return app
    }

    func testPlayerHasAirPlayButton() {
        let app = openNowPlaying()
        XCTAssertTrue(element(app, "airPlayButton").waitForExistence(timeout: 10))
        sleep(2)
        attachScreenshot(named: "player-airplay")
    }

    func testWidgetPreviewHasLargeWidget() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        jumpToSetting(app, search: "widget preview", resultId: "widgets.preview")
        let link = app.buttons["widgetPreviewLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()
        XCTAssertTrue(element(app, "widgetPreview").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "widgets-top")
        let large = element(app, "widgetLargeHeading")
        var scrolls = 0
        while !large.isHittable && scrolls < 14 { app.swipeUp(); scrolls += 1 }
        sleep(1)
        attachScreenshot(named: "widgets-large")
        app.swipeUp()
        attachScreenshot(named: "widgets-lower")
    }
}
