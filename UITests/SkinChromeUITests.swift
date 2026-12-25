import XCTest

// The app's tab bar and mini player must come back whenever a look's album page is left, and hide again when it returns.
final class SkinChromeUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
    }

    override func tearDown() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-ResetLook"]
        app.launch()
        sleep(2)
        app.terminate()
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-ResetLook"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        return app
    }

    private func assertAppChrome(_ app: XCUIApplication, _ when: String) {
        let albums = app.tabBars.buttons["Albums"]
        XCTAssertTrue(albums.waitForExistence(timeout: 10), "no tab bar \(when)")
        XCTAssertTrue(albums.isHittable, "tab bar hidden \(when)")
        XCTAssertTrue(app.buttons["miniPlayerOpen"].firstMatch.waitForExistence(timeout: 10), "no mini player \(when)")
        XCTAssertEqual(app.buttons.matching(identifier: "miniPlayerOpen").count, 1, "one mini player \(when)")
        XCTAssertFalse(element(app, "skinAlbumPlayPause").exists, "the look's mini player is still there \(when)")
    }

    private func assertLookChrome(_ app: XCUIApplication, _ when: String) {
        XCTAssertTrue(element(app, "skinAlbumPlayPause").waitForExistence(timeout: 10), "no look mini player \(when)")
        XCTAssertFalse(app.tabBars.buttons["Albums"].isHittable, "the app's tab bar shows \(when)")
        XCTAssertEqual(app.buttons.matching(identifier: "miniPlayerOpen").count, 1, "one mini player \(when)")
    }

    private func leaveNowPlaying(_ app: XCUIApplication, skin: String) {
        if element(app, "skin.nowplaying.\(skin)").exists {
            closeNowPlaying(app, skin: skin)
            settle()
        }
    }

    private func openLink(_ text: String) {
        XCUIDevice.shared.system.open(URL(string: text)!)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if ask.waitForExistence(timeout: 3) {
            ask.tap()
        }
    }

    func testPushFromHomeAndBack() {
        let app = launch(["-look.skin", "chain"])
        XCTAssertTrue(element(app, "skin.home.chain").waitForExistence(timeout: 60))
        let first = app.descendants(matching: .any).matching(identifier: "skinEra.album-1").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        first.tap()
        openAlbumAndPlay(app, skin: "chain")
        leaveNowPlaying(app, skin: "chain")
        assertLookChrome(app, "on an album opened from Home")
        goBack(app)
        XCTAssertTrue(element(app, "skin.home.chain").waitForExistence(timeout: 15))
        attachScreenshot(named: "chrome-home-after-back")
        element(app, "skinTab.library").tap()
        settle()
        assertAppChrome(app, "in the Library after Home's album")
        attachScreenshot(named: "chrome-library-after-home")
    }

    func testAnotherPageOnTop() {
        let app = launch(["-look.skin", "chain", "-OpenPage", "album:album-1"])
        openAlbumAndPlay(app, skin: "chain")
        leaveNowPlaying(app, skin: "chain")
        assertLookChrome(app, "on the first album")
        openLink("gufy://album?title=Night%20Orchard&artist=Aurora%20Vale")
        settle()
        assertLookChrome(app, "on the second album")
        attachScreenshot(named: "chrome-second-album")
        goBack(app)
        settle()
        assertAppChrome(app, "after going back")
        attachScreenshot(named: "chrome-after-second-album")
    }

    func testTabChangeAndReturn() {
        let app = launch(["-look.skin", "chain", "-OpenPage", "album:album-1"])
        openAlbumAndPlay(app, skin: "chain")
        leaveNowPlaying(app, skin: "chain")
        assertLookChrome(app, "on the first album")
        openLink("gufy://album?title=No%20Such%20Album&artist=Nobody")
        settle()
        attachScreenshot(named: "chrome-search-tab")
        assertAppChrome(app, "on the Search tab")
        tapTab(app, "Albums")
        settle()
        XCTAssertTrue(element(app, "skin.album.chain").waitForExistence(timeout: 15))
        assertLookChrome(app, "back on the Albums tab")
        attachScreenshot(named: "chrome-album-again")
    }

    func testSwitchToClassicAndBack() {
        let app = launch(["-OpenPage", "album:album-1"])
        XCTAssertTrue(element(app, "albumPlay").waitForExistence(timeout: 60))
        app.buttons["albumPlay"].firstMatch.tap()
        settle()
        pick(app, "chain")
        closeNowPlaying(app, skin: "chain")
        settle()
        XCTAssertTrue(element(app, "skin.album.chain").waitForExistence(timeout: 15))
        assertLookChrome(app, "after picking Chain")
        pick(app, "classic")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        settle()
        attachScreenshot(named: "chrome-classic-again")
        XCTAssertFalse(element(app, "skin.album.chain").exists)
        assertAppChrome(app, "after switching to Classic")
    }

    private func pick(_ app: XCUIApplication, _ skin: String) {
        // Classic's Now Playing is "nowPlayingBackground"; a look's is "skin.nowplaying.<name>".
        let now = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'nowPlayingBackground' OR identifier BEGINSWITH 'skin.nowplaying.'")).firstMatch
        if !now.waitForExistence(timeout: 5) {
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(now.waitForExistence(timeout: 15))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.45)).press(forDuration: 1.0)
        XCTAssertTrue(element(app, "lookSwap").waitForExistence(timeout: 15))
        let tile = element(app, "swap.\(skin)")
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.tap()
        sleep(1)
        element(app, "swapDone").tap()
        sleep(1)
    }
}
