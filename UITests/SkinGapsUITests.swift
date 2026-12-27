import XCTest

// Halo Home's Play button, Pocket Home's "Shuffle songs" row, and the Undo banner on Now Playing.
final class SkinGapsUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()
        return app
    }

    // Waits until Home's mini-player says the music is playing (its button reads "Pause").
    private func expectPlaying(_ app: XCUIApplication) {
        let button = element(app, "skinHomePlayPause")
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause'"), object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [playing], timeout: 20), .completed, "label: \(button.label)")
    }

    func testHaloPlayStartsTheEraAndOpenStillOpens() {
        let app = launch(["-look.skin", "halo"])
        XCTAssertTrue(element(app, "skin.home.halo").waitForExistence(timeout: 60))
        let plays = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'haloPlay.'"))
        XCTAssertTrue(plays.firstMatch.waitForExistence(timeout: 15))
        guard let play = plays.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            return XCTFail("no Play button on screen")
        }
        let era = String(play.identifier.dropFirst("haloPlay.".count))
        let open = element(app, "haloOpen.\(era)")
        XCTAssertTrue(open.isHittable)
        XCTAssertGreaterThanOrEqual(play.frame.height, 44)
        XCTAssertGreaterThanOrEqual(open.frame.width, 44)
        settle()
        attachScreenshot(named: "gaps-halo-home")

        play.tap()
        expectPlaying(app)
        attachScreenshot(named: "gaps-halo-home-playing")
        open.tap()
        XCTAssertTrue(element(app, "skin.album.halo").waitForExistence(timeout: 20))
    }

    func testPocketShuffleStartsPlayback() {
        let app = launch(["-look.skin", "pocket"])
        XCTAssertTrue(element(app, "skin.home.pocket").waitForExistence(timeout: 60))
        let row = element(app, "pocketMenu.shuffle")
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "gaps-pocket-home")
        if !row.isHittable { app.swipeUp() }
        row.tap()
        expectPlaying(app)
        settle()
        attachScreenshot(named: "gaps-pocket-home-playing")
    }

    func testBannerOnClassicNowPlaying() { checkBanner(skin: "classic") }
    func testBannerOnPocketNowPlaying() { checkBanner(skin: "pocket") }

    private func checkBanner(skin: String) {
        let app = launch(["-FakeHead", "-FakeHeadGesture", "shake", "-head.gestures.on", "YES",
                          "-look.skin", skin, "-OpenPage", "album:album-1"])
        // The album page's own Play button (classic calls it heroPlay when the album has art).
        let start = app.buttons.matching(NSPredicate(format: "identifier IN {'albumPlay', 'heroPlay'}")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 60))
        start.tap()

        let playPause = element(app, "playPauseButton")
        if !playPause.waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(playPause.waitForExistence(timeout: 30))
        sleep(6)   // the banner from starting the song has gone

        // Pause and play: the head tracker starts again, so the made-up shake plays again.
        playPause.tap()
        sleep(1)
        playPause.tap()
        let banner = element(app, "nowPlayingUndoBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "no banner on Now Playing")
        attachScreenshot(named: "gaps-banner-\(skin)")
        XCTAssertFalse(banner.frame.intersects(playPause.frame), "the banner covers the play button")
    }
}
