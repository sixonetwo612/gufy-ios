import XCTest

// "Show how it sounds": readings under lyrics in another script, and the Settings switch.
final class LyricsSoundsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Opens the lyrics of the first album's first song (made-up Japanese lines), takes a picture
    // and gives back the height of the current line's row.
    private func currentLineHeight(sounds: String, picture: String) -> CGFloat {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeForeignLyrics", "-lyrics.sounds", sounds]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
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
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        let lyricsButton = app.buttons["lyricsButton"].firstMatch
        XCTAssertTrue(lyricsButton.waitForExistence(timeout: 30))
        lyricsButton.tap()
        let current = element(app, "lyricsCurrentLine")
        XCTAssertTrue(current.waitForExistence(timeout: 30))
        sleep(2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = picture
        attachment.lifetime = .keepAlways
        add(attachment)
        let height = current.frame.height
        app.terminate()
        return height
    }

    func testReadingsShowUnderTheLines() {
        let on = currentLineHeight(sounds: "YES", picture: "Lyrics with how it sounds")
        let off = currentLineHeight(sounds: "NO", picture: "Lyrics without how it sounds")
        XCTAssertGreaterThan(on, off + 10)
    }

    func testSettingsHasTheSwitch() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        jumpToSetting(app, search: "show how it sounds", resultId: "lyrics.sounds")
        XCTAssertTrue(element(app, "lyricsSoundsToggle").waitForExistence(timeout: 10))
    }
}
