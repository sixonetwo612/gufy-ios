import XCTest

// Downloads (Phase 10) in the demo (-FakePlex): the button, the Downloads screen and the Settings section.
final class DownloadsUITests: XCTestCase {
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

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        return app
    }

    private func openFirstAlbum(_ app: XCUIApplication) {
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        XCTAssertTrue(element(app, "downloadButton").waitForExistence(timeout: 30))
    }

    private func openDownloadsScreen(_ app: XCUIApplication) {
        tapTab(app, "Home")
        let entry = element(app, "downloadsEntry")
        var swipes = 0
        while !(entry.exists && entry.isHittable) && swipes < 6 { app.swipeUp(); swipes += 1 }
        XCTAssertTrue(entry.waitForExistence(timeout: 20))
        entry.tap()
    }

    func testDownloadScreens() {
        let app = launch()

        openFirstAlbum(app)
        sleep(1)
        attachScreenshot(named: "31-downloads-album")

        openDownloadsScreen(app)
        XCTAssertTrue(element(app, "downloadsEmpty").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "31b-downloads-screen")

        // Settings, down to the Downloads section.
        tapTab(app, "Home")
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let offline = element(app, "offlineToggle")
        if !(offline.exists && offline.isHittable) { jumpToSetting(app, search: "offline mode", resultId: "downloads.offline") }
        XCTAssertTrue(offline.waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "31c-downloads-settings")
    }

    func testDownloadFinishes() throws {
        let app = launch()
        openFirstAlbum(app)
        let button = element(app, "downloadButton")
        button.tap()
        let done = NSPredicate(format: "value == %@", "done")
        expectation(for: done, evaluatedWith: button)
        waitForExpectations(timeout: 20)
        XCTAssertTrue(element(app, "downloadedMark").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "31d-downloads-done")

        openDownloadsScreen(app)
        XCTAssertTrue(element(app, "downloadRow").waitForExistence(timeout: 10))
    }
}
