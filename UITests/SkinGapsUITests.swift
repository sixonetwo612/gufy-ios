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
        // A 20-second banner: XCTest takes it for an alert and can spend 4 seconds on it before a tap.
        let app = openNowPlayingWithFakeShake(skin: "classic", extra: ["-UndoSeconds", "20"])
        let onNowPlaying = element(app, "nowPlayingUndoBanner")
        let undo = app.buttons["undoButton"].firstMatch
        expectGone(onNowPlaying, within: 30, "the banner from starting the song stayed")

        shakeAgain(app)
        XCTAssertTrue(onNowPlaying.waitForExistence(timeout: 15), "no banner on Now Playing")
        // Tapping the spot skips XCTest's search for alerts in the way.
        app.buttons["queueButton"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(element(app, "queueCurrent").waitForExistence(timeout: 10), "the queue did not open")
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no Undo button on the queue")
        settle()
        attachScreenshot(named: "queue-with-undo-banner")
        XCTAssertFalse(onNowPlaying.exists, "Now Playing's banner should give way to the queue's")
        // The album page under Now Playing keeps its own banner in the tree, covered: tap the one that can be tapped.
        let onQueue = app.buttons.matching(identifier: "undoButton").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(onQueue, "the Undo button can't be tapped")
        onQueue?.tap()
        expectGone(undo, within: 3, "the banner stayed after Undo")

        // The queue is still open and can be used.
        XCTAssertTrue(element(app, "queueCurrent").waitForExistence(timeout: 10))
        let row = app.buttons["queueRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.isHittable, "a queue row can't be tapped")
    }

    // Plays the first album with the made-up shake on, and waits on Now Playing until no banner is left.
    private func openNowPlayingWithFakeShake(skin: String, extra: [String] = []) -> XCUIApplication {
        let app = launch(["-FakeHead", "-FakeHeadGesture", "shake", "-head.gestures.on", "YES",
                          "-look.skin", skin, "-OpenPage", "album:album-1"] + extra)
        // The album page's own Play button (classic calls it heroPlay when the album has art).
        let start = app.buttons.matching(NSPredicate(format: "identifier IN {'albumPlay', 'heroPlay'}")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 60))
        start.tap()

        let playPause = element(app, "playPauseButton")
        if !playPause.waitForExistence(timeout: 5) {
            let mini = element(app, "miniPlayer")
            // The tap can be lost while the page is still busy (as in SkinShuffleUITests): once more, then.
            if !mini.waitForExistence(timeout: 15), !playPause.exists { start.tap() }
            XCTAssertTrue(mini.waitForExistence(timeout: 30))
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

    private func expectGone(_ thing: XCUIElement, within seconds: TimeInterval, _ message: String) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: thing)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: seconds), .completed, message)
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
