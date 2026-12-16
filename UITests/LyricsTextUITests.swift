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
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let sizePicker = element(app, "lyricsSizePicker")
        let fontPicker = element(app, "lyricsFontPicker")
        let alignPicker = element(app, "lyricsAlignPicker")
        // Jump to the first lyric row with Settings search (the list builds rows only near the screen) ...
        if !sizePicker.exists { jumpToSetting(app, search: "lyric text size", resultId: "lyrics.size") }
        XCTAssertTrue(sizePicker.waitForExistence(timeout: 10))
        // ... then short drags until all three rows are on screen together (up if they are below, down if past).
        func drag(from: CGFloat, to: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
        }
        var drags = 0
        while !(sizePicker.isHittable && fontPicker.exists && fontPicker.isHittable
                && alignPicker.exists && alignPicker.isHittable) && drags < 16 {
            if sizePicker.exists && sizePicker.frame.minY < 120 { drag(from: 0.4, to: 0.6) } else { drag(from: 0.7, to: 0.5) }
            drags += 1
        }
        XCTAssertTrue(sizePicker.isHittable)
        XCTAssertTrue(fontPicker.exists)
        XCTAssertTrue(alignPicker.exists)
        attachScreenshot(named: "Lyric text settings")
    }
}
