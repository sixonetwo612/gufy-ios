import XCTest

// Halo Home's Play button, Pocket Home's "Shuffle songs" row, and the Undo banner on Now Playing
// and on the queue opened from it.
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

    // The queue has its own Undo banner: open the queue while Now Playing shows one, and use Undo there.
    func testQueueOpensWhileUndoBannerShows() {
        let app = openNowPlayingWithFakeShake(skin: "classic")
        let playPause = element(app, "playPauseButton")
        let onNowPlaying = element(app, "nowPlayingUndoBanner")
        let undo = app.buttons["undoButton"].firstMatch

        // The banner lasts only 4 seconds, so a slow runner can miss it: then close the queue and shake again.
        var usable = false
        for attempt in 1...3 where !usable {
            if attempt > 1 {
                pullDown(app)      // close the queue
                XCTAssertTrue(playPause.waitForExistence(timeout: 10))
            }
            shakeAgain(app)
            XCTAssertTrue(onNowPlaying.waitForExistence(timeout: 15), "no banner on Now Playing")
            app.buttons["queueButton"].firstMatch.tap()
            if undo.waitForExistence(timeout: 3) {
                attachScreenshot(named: "queue-with-undo-banner")
                usable = undo.exists && undo.isHittable
            }
        }
        XCTAssertTrue(usable, "no Undo button to tap on the queue")
        if usable {
            XCTAssertFalse(onNowPlaying.exists, "Now Playing's banner should give way to the queue's")
            undo.tap()
            // Only that the banner leaves: whether Undo goes back a song or restarts it depends on the timing.
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: undo)
            XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 3), .completed, "the banner stayed after Undo")
        }

        // The queue is still open and can be used.
        XCTAssertTrue(element(app, "queueCurrent").waitForExistence(timeout: 10))
        let row = app.buttons["queueRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.isHittable, "a queue row can't be tapped")
    }

    // Plays the first album with the made-up shake on, and waits on Now Playing until no banner is left.
    private func openNowPlayingWithFakeShake(skin: String) -> XCUIApplication {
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
        return app
    }

    // Pause and play: the head tracker starts again, so the made-up shake plays again.
    private func shakeAgain(_ app: XCUIApplication) {
        let playPause = element(app, "playPauseButton")
        playPause.tap()
        sleep(1)
        playPause.tap()
    }

    private func pullDown(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    private func checkBanner(skin: String) {
        let app = openNowPlayingWithFakeShake(skin: skin)
        let playPause = element(app, "playPauseButton")
        shakeAgain(app)
        let banner = element(app, "nowPlayingUndoBanner")
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "no banner on Now Playing")
        attachScreenshot(named: "gaps-banner-\(skin)")
        XCTAssertFalse(banner.frame.intersects(playPause.frame), "the banner covers the play button")
    }
}
