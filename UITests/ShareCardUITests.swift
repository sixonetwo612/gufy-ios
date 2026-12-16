import XCTest

// Sharing pictures: the lyric picker (with a screenshot) and the song card from the cover's menu.
final class ShareCardUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // Starts the fake app and plays the first song of the first album; opens Now Playing.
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

    func testLyricShareSheetWithTwoLines() {
        let app = openNowPlaying()
        let lyricsButton = app.buttons["lyricsButton"].firstMatch
        XCTAssertTrue(lyricsButton.waitForExistence(timeout: 30))
        lyricsButton.tap()
        XCTAssertTrue(element(app, "lyricsCurrentLine").waitForExistence(timeout: 30))

        let share = element(app, "lyricShareButton")
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()
        XCTAssertTrue(element(app, "lyricShareSheet").waitForExistence(timeout: 10))

        // Pick two lines (the playing line may already be one of them).
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lyricPick-'"))
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(picks.count, 2)
        let selected = NSPredicate(format: "isSelected == true")
        for index in 0..<min(picks.count, 6) {
            if picks.matching(selected).count >= 2 { break }
            let button = picks.element(boundBy: index)
            if !button.isSelected { button.tap() }
        }
        XCTAssertEqual(picks.matching(selected).count, 2)
        XCTAssertTrue(element(app, "lyricShareSend").waitForExistence(timeout: 20))
        sleep(2)
        attachScreenshot(named: "lyric-share-two-lines")
    }

    func testSongCardFromCoverMenu() {
        let app = openNowPlaying()
        // Hold the right half of the cover (the left part has the invisible Close button in the demo).
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.3)).press(forDuration: 1.0)
        let entry = app.buttons["Share"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(element(app, "songShareSheet").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "songShareButton").waitForExistence(timeout: 20))
        attachScreenshot(named: "song-share-card")
    }
}
