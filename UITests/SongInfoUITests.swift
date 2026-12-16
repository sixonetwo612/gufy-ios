import XCTest

// Song info in the demo (-FakePlex): open Now Playing, tap the info button, see the made-up map.
final class SongInfoUITests: XCTestCase {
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

    func testSongInfoSheetShowsTheFakeMap() {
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
        let button = element(app, "songInfoButton")
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()

        let tempo = element(app, "songInfoTempo")
        XCTAssertTrue(tempo.waitForExistence(timeout: 20))
        XCTAssertTrue(tempo.label.contains("120 BPM"), "Tempo tile said: \(tempo.label)")
        XCTAssertTrue(element(app, "songInfoKey").label.contains("A minor"))
        XCTAssertTrue(element(app, "songInfoChart").exists)
        sleep(1)
        attachScreenshot(named: "song-info")

        // Pull the sheet down to close it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 10))
    }
}
