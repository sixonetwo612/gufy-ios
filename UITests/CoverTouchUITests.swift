import XCTest

// Touching the Now Playing cover in the demo (-FakePlex): double-tap likes, hold gives a menu,
// pulling down still closes the page, pinch opens the full-size viewer.
// Always the RIGHT half of the cover: the top-left has an invisible Close button in the demo.
final class CoverTouchUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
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

    // Starts the demo, plays an album's first song and opens Now Playing.
    private func openNowPlaying() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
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
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "nowPlayingCover").waitForExistence(timeout: 10))
        return app
    }

    // A spot on the right half of the cover.
    private func spot(_ app: XCUIApplication, dy: CGFloat = 0.4) -> XCUICoordinate {
        return element(app, "nowPlayingCover").coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: dy))
    }

    func testDoubleTapLikesAndStaysLiked() {
        let app = openNowPlaying()
        spot(app).doubleTap()
        attachScreenshot(named: "cover-double-tap-heart")

        func likedInMore() -> Bool {
            app.buttons["moreButton"].firstMatch.tap()
            let like = element(app, "likeButton")
            XCTAssertTrue(like.waitForExistence(timeout: 10))
            let liked = (like.value as? String) == "liked"
            app.swipeDown()   // closes the More sheet
            XCTAssertTrue(element(app, "nowPlayingCover").waitForExistence(timeout: 10))
            return liked
        }
        XCTAssertTrue(likedInMore(), "a double tap should like the song")

        // A second double tap never unlikes.
        spot(app).doubleTap()
        XCTAssertTrue(likedInMore(), "a second double tap must keep it liked")
    }

    func testHoldShowsTheMenu() {
        let app = openNowPlaying()
        spot(app).press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Song info"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Share"].exists)
        XCTAssertTrue(app.buttons["Full size"].exists)
        attachScreenshot(named: "cover-hold-menu")
    }

    func testHoldThenDragDownKeepsNowPlayingOpen() {
        let app = openNowPlaying()
        let start = spot(app, dy: 0.3)
        start.press(forDuration: 1.2, thenDragTo: spot(app, dy: 1.6))
        sleep(1)
        attachScreenshot(named: "cover-hold-then-drag")
        // Close whatever menu may still be open, then the page must still be there.
        if app.buttons["Song info"].exists { app.tap() }
        XCTAssertTrue(element(app, "nowPlayingTitle").exists, "hold then drag must not close Now Playing")
    }

    func testPullDownOnTheCoverClosesNowPlaying() {
        let app = openNowPlaying()
        spot(app, dy: 0.2).press(forDuration: 0.1, thenDragTo: spot(app, dy: 3.0))
        XCTAssertTrue(app.buttons["miniPlayerOpen"].firstMatch.waitForExistence(timeout: 10))
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "nowPlayingTitle"))
        waitForExpectations(timeout: 10)
        attachScreenshot(named: "cover-pull-down-closed")
    }

    func testGoToAlbumOpensTheAlbum() {
        let app = openNowPlaying()
        spot(app).press(forDuration: 1.2)
        let goTo = app.buttons["Go to album"]
        XCTAssertTrue(goTo.waitForExistence(timeout: 10))
        goTo.tap()
        XCTAssertTrue(element(app, "albumTitle").waitForExistence(timeout: 15))
        XCTAssertFalse(element(app, "nowPlayingTitle").exists, "Now Playing should close")
        attachScreenshot(named: "cover-go-to-album")
    }

    func testPinchOpensTheViewerAndItCloses() {
        let app = openNowPlaying()
        element(app, "nowPlayingCover").pinch(withScale: 2.0, velocity: 2.0)
        let close = element(app, "coverViewerClose")
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        attachScreenshot(named: "cover-viewer")
        // One tap on the picture closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: close)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(element(app, "nowPlayingTitle").exists)
    }
}
