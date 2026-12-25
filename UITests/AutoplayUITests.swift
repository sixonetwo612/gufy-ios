import XCTest

// Autoplay: when the last song of the queue plays, the best-fitting next song is added by itself, and playback
// goes on after the queue's end. Uses the made-up library (-FakePlex); the second test uses 30 to 34 second songs.
final class AutoplayUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "playlist:p1"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()
        return app
    }

    // Scrolls the playlist to its end and plays its last song (the queue is then the whole playlist).
    private func playLastSong(_ app: XCUIApplication) {
        let first = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 90))
        for _ in 0..<8 { app.swipeUp() }
        let rows = app.buttons.matching(identifier: "trackRow").allElementsBoundByIndex
        XCTAssertFalse(rows.isEmpty)
        rows[rows.count - 1].tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 60))
    }

    // The last song starts: a song with the "Autoplay" caption shows up in Next up.
    func testAutoplayAddsASongAfterTheLastSong() {
        let app = launch([])
        playLastSong(app)
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        let queueButton = app.buttons["queueButton"].firstMatch
        XCTAssertTrue(queueButton.waitForExistence(timeout: 60))
        queueButton.tap()
        XCTAssertTrue(element(app, "queueCurrent").waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "queueAutoplayRow").waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "queueAutoplayToggle").exists)
        attachScreenshot(named: "autoplay-queue")
    }

    // The last song ends by itself: another song plays and playback is still on.
    func testQueueEndKeepsPlaying() {
        let app = launch(["-FakeShortSongs"])
        playLastSong(app)
        let title = element(app, "miniPlayerTitle")
        XCTAssertTrue(title.waitForExistence(timeout: 60))
        // Fake titles repeat across albums, so the song is told apart by title and artist together.
        let artist = element(app, "miniPlayerArtist")
        func song() -> String { title.label + " | " + (artist.exists ? artist.label : "") }
        let before = song()
        var changed = false
        for _ in 0..<75 {
            if song() != before { changed = true; break }
            sleep(1)
        }
        if !changed { attachScreenshot(named: "autoplay-no-change") }
        XCTAssertTrue(changed, "No new song after the last one ended")
        XCTAssertEqual(element(app, "miniPlayPause").label, "Pause", "Playback stopped after the queue's end")
        attachScreenshot(named: "autoplay-keeps-playing")
    }
}
