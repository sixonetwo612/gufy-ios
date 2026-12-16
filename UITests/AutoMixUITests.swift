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
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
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
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()

        // The list only builds rows it shows, and the switch and the last option may not fit on
        // screen together. So check the options first, then scroll back up to the switch.
        let toggle = app.switches["automixToggle"]
        let longer = app.switches["automixLongToggle"]
        // Both moves use Settings search (jumpToSetting), not swipes: swiping this long list is slow on CI.
        jumpToSetting(app, search: "longer blends", resultId: "sound.long")
        XCTAssertTrue(longer.waitForExistence(timeout: 20), "The Longer blends option never showed")
        attachScreenshot(named: "automix-settings")
        // Jump back to the AutoMix switch: it lands at the top with the gapless option right under it.
        jumpToSetting(app, search: "automix", resultId: "sound.automix")
        XCTAssertTrue(toggle.waitForExistence(timeout: 20), "The AutoMix switch never showed")
        XCTAssertTrue(app.switches["automixGaplessToggle"].waitForExistence(timeout: 5))

        // Let the list stop moving after the jump, then check the switch is still where we think.
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let gapless = app.switches["automixGaplessToggle"]

        // Switching AutoMix off hides its options. Tap the switch itself, at the row's right side.
        // The proof that it worked is the options disappearing (when they go, the list shrinks and the
        // switch itself may scroll out of view, so its value is not read afterwards). If they are still
        // there after 6 s the tap missed, so tap once more, but only while the switch still reads "on".
        XCTAssertEqual(toggle.value as? String, "1", "AutoMix should start switched on")
        for attempt in 0..<2 where gapless.exists {
            if attempt > 0 {
                if toggle.exists && (toggle.value as? String) == "0" { break } // it did switch, just slowly
                Thread.sleep(forTimeInterval: 1)
            }
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            // A timeout here is not a failure, we just tap again.
            let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: gapless)
            _ = XCTWaiter().wait(for: [hidden], timeout: 6)
        }
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: gapless)
        waitForExpectations(timeout: 10)
    }
}
