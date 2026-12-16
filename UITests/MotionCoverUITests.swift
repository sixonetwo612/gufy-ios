import XCTest

// Moving covers inside the app. With -FakeMotion every album gets one made-up looping video,
// so this runs the real player path on the simulator without any network.
final class MotionCoverUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(motion: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = motion ? ["-FakePlex", "-FakeMotion"] : ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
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

    // An album page shows a moving cover, and so does the mini player once a song plays.
    func testAlbumPageAndMiniPlayerMove() {
        let app = launch(motion: true)
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))

        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        XCTAssertTrue(element(app, "albumTitle").waitForExistence(timeout: 30))

        // The video is made on first use, then fades in over the still cover.
        XCTAssertTrue(element(app, "motionCover.header").waitForExistence(timeout: 60),
                      "the album page's cover should be moving")
        sleep(1)
        attachScreenshot(named: "moving-cover")

        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        let mini = element(app, "miniPlayer")
        XCTAssertTrue(mini.waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 30))
        let inMini = mini.descendants(matching: .any).matching(identifier: "motionCover").firstMatch
        XCTAssertTrue(inMini.waitForExistence(timeout: 30),
                      "the mini player's cover should be moving")
        sleep(1)
        attachScreenshot(named: "moving-cover-mini-player")
    }

    // Without -FakeMotion the demo shows stills only.
    func testNoMovingCoverWithoutFakeMotion() {
        let app = launch(motion: false)
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        XCTAssertTrue(element(app, "albumTitle").waitForExistence(timeout: 30))
        sleep(3)
        XCTAssertFalse(element(app, "motionCover.header").exists)
        XCTAssertFalse(element(app, "motionCover.grid").exists)
    }

    // The album grid covers move too.
    func testAlbumGridMoves() {
        let app = launch(motion: true)
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        // Albums in the grid move.
        XCTAssertTrue(element(app, "motionCover.grid").waitForExistence(timeout: 60))
        sleep(1)
        attachScreenshot(named: "moving-cover-grid")
    }
}
