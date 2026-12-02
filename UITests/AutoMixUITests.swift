import XCTest

// AutoMix in the demo (-FakePlex -FakeAutoMix): a made-up blend is made at once, the "Mix" pill
// shows, and near the end of the song the player moves on to the next song through the blend.
final class AutoMixUITests: XCTestCase {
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

    // Plays an album song and opens Now Playing.
    private func startPlaying(_ app: XCUIApplication) {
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
        XCTAssertTrue(element(app, "progressSlider").waitForExistence(timeout: 30))
    }

    // The blend appears as a "Mix" pill, and the song then changes through it.
    // The fake blend starts 4 seconds before the song's end, so jumping to 95 percent leaves
    // about 3 to 10 seconds to wait. The whole test takes well under a minute.
    func testMixPillAndSongChange() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAutoMix"]
        app.launch()
        startPlaying(app)

        // The pills (quality, shuffle, repeat, mix) are one element; its text holds "Mix" when a blend is ready.
        let pills = element(app, "statePills")
        XCTAssertTrue(pills.waitForExistence(timeout: 30))
        var sawMix = false
        for _ in 0..<30 {
            if pills.label.lowercased().contains("mix") { sawMix = true; break }
            sleep(1)
        }
        XCTAssertTrue(sawMix, "The Mix pill never showed")
        attachScreenshot(named: "automix-pill")

        // Jump close to the end of the song and wait for the next song.
        let title = element(app, "nowPlayingTitle")
        let before = title.label
        element(app, "progressSlider").adjust(toNormalizedSliderPosition: 0.95)
        var changed = false
        for _ in 0..<40 {
            if title.label != before { changed = true; break }
            sleep(1)
        }
        XCTAssertTrue(changed, "The song did not change through the blend")
        attachScreenshot(named: "automix-next-song")
    }

    // The AutoMix switch in Settings > Sound, and the two options that go with it.
    func testAutoMixSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAutoMix"]
        app.launch()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()

        let toggle = element(app, "automixToggle")
        var swipes = 0
        while !toggle.isHittable && swipes < 6 { app.swipeUp(); swipes += 1 }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "automixGaplessToggle").exists)
        attachScreenshot(named: "automix-settings")

        // Switching AutoMix off hides its options.
        toggle.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "automixGaplessToggle"))
        waitForExpectations(timeout: 10)
    }
}
