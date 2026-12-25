import XCTest

// Fake library: the playlist page shows Shuffle, and tapping it starts playback (no network).
// Fake playlist p1 ("Late Night Drive") holds every 4th of the 50 fake songs: 13 songs.
final class PlaylistShuffleUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPlaylistPageHasShuffle() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "playlist:p1"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()

        // CI runners sometimes stall for 60-90 s, so wait long.
        let shuffle = element(app, "playlistShuffle")
        XCTAssertTrue(shuffle.waitForExistence(timeout: 30))
        XCTAssertTrue(shuffle.isHittable)
        let meta = element(app, "playlistMeta")
        XCTAssertTrue(meta.waitForExistence(timeout: 10))
        XCTAssertTrue(meta.label.hasPrefix("13 songs"), "meta line was: \(meta.label)")
        attachScreenshot(named: "playlist-page")

        shuffle.tap()
        // Playing: the mini player shows a song title.
        XCTAssertTrue(element(app, "miniPlayerTitle").waitForExistence(timeout: 20))
        attachScreenshot(named: "playlist-shuffled")
    }
}
