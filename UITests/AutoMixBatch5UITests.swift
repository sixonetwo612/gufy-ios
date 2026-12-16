import XCTest

// Phase 12 batch 5, in the demo (-FakePlex -FakeAutoMix): the "Next mix style" picker in Now Playing > More,
// the Quick and Long styles in Settings > Sound, and the song menu item "Mix into this now".
final class AutoMixBatch5UITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAutoMix"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    // Opens the first album and plays its first song (the album page stays on screen, with the mini player).
    private func playFirstAlbumSong(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
    }

    private func openMore(_ app: XCUIApplication) {
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        app.buttons["moreButton"].firstMatch.tap()
        XCTAssertTrue(element(app, "statePills").waitForExistence(timeout: 30))
    }

    // More > Next mix style: Default at first, then Quick once picked.
    func testNextMixStylePicker() {
        let app = launch()
        playFirstAlbumSong(app)
        openMore(app)
        let row = element(app, "nextMixStyleButton")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "The Next mix style row never showed")
        XCTAssertTrue(row.label.contains("Default"))
        attachScreenshot(named: "next-mix-style-default")
        row.tap()
        let quick = app.buttons["Quick"].firstMatch
        XCTAssertTrue(quick.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Long"].firstMatch.exists)
        attachScreenshot(named: "next-mix-style-menu")
        quick.tap()
        let picked = NSPredicate(format: "label CONTAINS 'Quick'")
        expectation(for: picked, evaluatedWith: element(app, "nextMixStyleButton"))
        waitForExpectations(timeout: 10)
        attachScreenshot(named: "next-mix-style-quick")
    }

    // Settings > Sound > Style lists Quick and Long next to the old styles.
    func testSettingsStyleListShowsQuickAndLong() {
        let app = launch()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        let picker = element(app, "automixStylePicker")
        // Settings search instead of swiping through the long list (slow on CI).
        jumpToSetting(app, search: "style automix", resultId: "sound.style")
        XCTAssertTrue(picker.waitForExistence(timeout: 20), "The Style picker never showed")
        sleep(1)
        picker.tap()
        XCTAssertTrue(app.buttons["Quick"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Long"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Smooth"].firstMatch.exists)
        attachScreenshot(named: "settings-style-list-quick-long")
    }

    // Swiping a song row while music plays offers "Mix into this now"; tapping it shows the Mix pill.
    func testMixIntoThisNowShowsMixPill() {
        let app = launch()
        playFirstAlbumSong(app)
        let second = app.buttons.matching(identifier: "trackRow").element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 30))
        let start = second.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        let end = second.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        let mixNow = element(app, "mixIntoNowButton")
        XCTAssertTrue(mixNow.waitForExistence(timeout: 10), "Mix into this now was not offered")
        attachScreenshot(named: "mix-into-this-now-swipe")
        mixNow.tap()

        // The pill shows while the blend is asked for, and stays once it is lined up (or the song was skipped to).
        openMore(app)
        let pills = element(app, "statePills")
        var sawMix = false
        for _ in 0..<25 {
            if pills.label.lowercased().contains("mix") { sawMix = true; break }
            sleep(1)
        }
        attachScreenshot(named: "mix-into-this-now-pill")
        XCTAssertTrue(sawMix, "The Mix pill never showed")
    }
}
