import XCTest

// Lyric text settings: the lyrics page with big, centred, rounded text, and the three pickers in Settings.
final class LyricsTextUITests: XCTestCase {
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

    func testLyricsHugeCentreRounded() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-lyrics.size", "huge", "-lyrics.align", "centre", "-lyrics.font", "rounded"]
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
        XCTAssertTrue(element(app, "lyricsScroll").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "lyricsCurrentLine").waitForExistence(timeout: 30))
        sleep(1)
        attachScreenshot(named: "Lyrics huge centre rounded")
    }

    func testLyricTextSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launch()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let sizePicker = element(app, "lyricsSizePicker")
        var swipes = 0
        while !sizePicker.isHittable && swipes < 14 { app.swipeUp(); swipes += 1 }
        XCTAssertTrue(sizePicker.waitForExistence(timeout: 10))
        // The list builds rows only when they come into view: scroll a little more so the font and
        // alignment rows below the size row exist.
        app.swipeUp()
        XCTAssertTrue(element(app, "lyricsFontPicker").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "lyricsAlignPicker").waitForExistence(timeout: 10))
        attachScreenshot(named: "Lyric text settings")
    }
}
