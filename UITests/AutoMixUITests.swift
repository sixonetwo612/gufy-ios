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
    // -FakeShortSongs makes the songs 30 to 34 seconds long and the fake blend starts 4 seconds
    // before the end, so the song changes by itself in about half a minute (no dragging needed:
    // the simulator's slider drag does not always let go, and then no seek happens).
    func testMixPillAndSongChange() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAutoMix", "-FakeShortSongs"]
        app.launch()
        startPlaying(app)
        let title = element(app, "nowPlayingTitle")
        let before = title.label

        // The pills (quality, shuffle, repeat, mix) are one element in the More sheet; its text holds "Mix" when a blend is ready.
        app.buttons["moreButton"].firstMatch.tap()
        let pills = element(app, "statePills")
        XCTAssertTrue(pills.waitForExistence(timeout: 30))
        var sawMix = false
        for _ in 0..<25 {
            if pills.label.lowercased().contains("mix") { sawMix = true; break }
            sleep(1)
        }
        XCTAssertTrue(sawMix, "The Mix pill never showed")
        attachScreenshot(named: "automix-pill")
        // Close the More sheet by pulling it down, then wait for the song to change.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))

        // Wait for the next song.
        var changed = false
        for _ in 0..<50 {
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

        // The list only builds rows it shows. Scroll until the AutoMix switch itself is on screen
        // (scrolling only to the last option can push the switch off the top and drop it).
        let toggle = app.switches["automixToggle"]
        let longer = app.switches["automixLongToggle"]
        var swipes = 0
        while !(toggle.exists && toggle.isHittable) && swipes < 10 { app.swipeUp(); swipes += 1 }
        // If we went past it, come back up a little.
        var back = 0
        while !(toggle.exists && toggle.isHittable) && back < 10 { app.swipeDown(); back += 1 }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(toggle.isHittable, "The AutoMix switch is not on screen")
        XCTAssertTrue(app.switches["automixGaplessToggle"].waitForExistence(timeout: 5))
        XCTAssertTrue(longer.waitForExistence(timeout: 5))
        attachScreenshot(named: "automix-settings")

        // Switching AutoMix off hides its options. Tap the switch itself, at the row's right side.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.switches["automixGaplessToggle"])
        waitForExpectations(timeout: 10)
    }
}
