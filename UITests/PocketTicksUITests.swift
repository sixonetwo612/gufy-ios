import XCTest

// Pocket: the tick ring round the click wheel, on Home (one per era), the album (one per song) and Now Playing
// (one per song in the queue). Screenshots, normal and Saver; the ring is a still picture in both.
final class PocketTicksUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    private func check(_ extra: [String], name: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-look.skin", "pocket", "-OpenPage", "album:album-1"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()
        openAlbumAndPlay(app, skin: "pocket")
        attachScreenshot(named: "ticks-\(name)-album")
        openNowPlaying(app, skin: "pocket")
        settle()
        attachScreenshot(named: "ticks-\(name)-nowplaying")
        closeNowPlaying(app, skin: "pocket")
        goBack(app)
        XCTAssertTrue(app.tabBars.buttons["Albums"].waitForExistence(timeout: 10))
        tapTab(app, "Home")
        XCTAssertTrue(element(app, "skin.home.pocket").waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "ticks-\(name)-home")
    }

    func testRing() { check([], name: "normal") }
    func testRingUnderSaver() { check(["-look.saver", "YES"], name: "saver") }
}
