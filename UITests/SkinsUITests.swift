import XCTest

// Looks as themes: a screenshot of Now Playing, the album page and Home for every built look,
// the quick-swap screen (hold the Now Playing background) and the Looks page in Settings.
// Uses the made-up library (-FakePlex) and made-up art (-FakeArt); album-1 has the full art.
final class SkinsUITests: XCTestCase, SkinSteps {
    // Set by the tests that save a look, so later test files (they share the simulator) start on Classic.
    private var savedALook = false

    override func setUp() {
        continueAfterFailure = true
        savedALook = false
    }

    override func tearDown() {
        if savedALook {
            let app = XCUIApplication()
            app.launchArguments = ["-FakePlex", "-ResetLook"]
            app.launch()
            sleep(2)
            app.terminate()
        }
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()
        return app
    }

    private func checkLook(_ skin: String) {
        let app = launch(["-look.skin", skin, "-OpenPage", "album:album-1"])
        openAlbumAndPlay(app, skin: skin)

        openNowPlaying(app, skin: skin)
        settle()
        attachScreenshot(named: "skin-\(skin)-nowplaying")
        if skin == "pocket" {
            // The fake album has several songs, so the queue line "N of M" shows.
            let line = element(app, "pocketQueueLine")
            XCTAssertTrue(line.waitForExistence(timeout: 10))
            XCTAssertTrue(line.label.contains(" of "), "queue line was: \(line.label)")
        }

        if ["case", "titlecard", "wheel"].contains(skin) {
            XCTAssertTrue(element(app, "airPlayButton").exists, "AirPlay sits opposite the heart")
        }

        // Close Now Playing: on the album page the look's slim mini player replaces the app's chrome.
        closeNowPlaying(app, skin: skin)
        settle()
        attachScreenshot(named: "skin-\(skin)-album")
        XCTAssertFalse(app.tabBars.buttons["Albums"].isHittable, "the app's tab bar should be hidden on a skin's album page")
        XCTAssertEqual(app.buttons.matching(identifier: "miniPlayerOpen").count, 1)
        XCTAssertTrue(element(app, "skinAlbumPlayPause").isHittable)
        if skin == "pocket" {
            XCTAssertTrue(element(app, "pocketHub").isHittable, "the wheel should not be covered")
        }

        // Back out of the album: the app's tab bar returns. Then Home.
        goBack(app)
        XCTAssertTrue(app.tabBars.buttons["Albums"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Albums"].isHittable)
        tapTab(app, "Home")
        XCTAssertTrue(element(app, "skin.home.\(skin)").waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "skin-\(skin)-home")

        // The skin owns the chrome on Home: the app's tab bar and mini-player are gone, the skin's are there.
        XCTAssertFalse(app.tabBars.buttons["Albums"].isHittable, "the app's tab bar should be hidden on a skin's Home")
        XCTAssertFalse(element(app, "miniPlayer").exists, "the app's mini-player should be hidden on a skin's Home")
        XCTAssertFalse(app.buttons["miniPlayerOpen"].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "skinHomePlayPause").count, 1)
        XCTAssertTrue(element(app, "skinHomeMiniOpen").exists)
        XCTAssertTrue(element(app, "skinTab.home").exists)
        XCTAssertTrue(element(app, "skinTab.library").exists)
        XCTAssertTrue(element(app, "skinTab.search").exists)

        // Library switches to the Albums tab and the app's tab bar comes back; then go Home again.
        element(app, "skinTab.library").tap()
        XCTAssertTrue(app.tabBars.buttons["Albums"].waitForExistence(timeout: 10))
        tapTab(app, "Home")
        XCTAssertTrue(element(app, "skin.home.\(skin)").waitForExistence(timeout: 15))
    }

    func testSandwich() { checkLook("sandwich") }
    func testChain() { checkLook("chain") }
    func testCase() { checkLook("case") }
    func testWheel() { checkLook("wheel") }
    func testTitleCard() { checkLook("titlecard") }
    func testLineup() { checkLook("lineup") }
    func testHalo() { checkLook("halo") }
    func testContact() { checkLook("contact") }
    func testPocket() { checkLook("pocket") }
    func testStencil() { checkLook("stencil") }
    func testTime() { checkLook("time") }
    func testRoster() { checkLook("roster") }
    func testXray() { checkLook("xray") }

    // Hold the Now Playing background: the swap screen opens; picking Chain applies at once.
    func testSwapScreen() {
        savedALook = true
        // Start on Classic with no -look.skin argument: a launch argument would override the saved pick
        // and undo the swap as soon as the app re-reads its settings.
        let app = launch(["-OpenPage", "album:album-1"])
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        play.tap()
        settle()
        if !element(app, "nowPlayingBackground").waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }

        // Hold a bare spot at the left edge (the middle of the screen is full of controls).
        XCTAssertTrue(element(app, "nowPlayingBackground").waitForExistence(timeout: 15))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.45)).press(forDuration: 1.0)
        XCTAssertTrue(element(app, "lookSwap").waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "skin-swap")

        let chain = element(app, "swap.chain")
        XCTAssertTrue(chain.waitForExistence(timeout: 15))
        chain.tap()
        sleep(1)
        attachScreenshot(named: "skin-swap-picked")
        let done = element(app, "swapDone")
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        sleep(1)
        attachScreenshot(named: "skin-swap-done")
        XCTAssertTrue(element(app, "skin.nowplaying.chain").waitForExistence(timeout: 15))
    }

    // Settings > Looks: the grid shows every look; a pick survives a relaunch.
    func testLooksPage() {
        savedALook = true
        var app = launch([])
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        jumpToSetting(app, search: "looks", resultId: "looks.open")
        let link = element(app, "looksLink")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()
        XCTAssertTrue(element(app, "skin.classic").waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "skin-looks-page")

        let pick = element(app, "skin.case")
        XCTAssertTrue(pick.waitForExistence(timeout: 15))
        // On small phones its row starts half off the screen: scroll until the whole tile shows.
        for _ in 0..<4 where pick.frame.maxY > app.frame.maxY - 20 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1)
        }
        pick.tap()
        sleep(1)
        app.terminate()

        // Relaunch without -look.skin: the saved look is still Case.
        app = launch(["-OpenPage", "album:album-1"])
        XCTAssertTrue(element(app, "skin.album.case").waitForExistence(timeout: 60))
    }
}
