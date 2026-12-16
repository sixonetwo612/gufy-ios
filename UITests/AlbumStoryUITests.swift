import XCTest

// Batch 9e: "Play as a story" on an album shows a story card over Now Playing.
final class AlbumStoryUITests: XCTestCase {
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

    func testPlayAsStoryShowsCard() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-b9.storySeconds", "60"]   // the card must outlast opening Now Playing
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()

        let button = element(app, "storyPlayButton")
        var tries = 0
        while !button.waitForExistence(timeout: 3) && tries < 4 {
            app.swipeUp(); tries += 1
        }
        XCTAssertTrue(button.exists)
        button.tap()

        // The card is on Now Playing: open it if it did not open on its own.
        if !element(app, "nowPlayingTitle").waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        let card = element(app, "storyCard")
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "album-story"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertTrue(card.label.lowercased().contains("song 1 of"), card.label)   // the heading is shown in capitals
    }
}
