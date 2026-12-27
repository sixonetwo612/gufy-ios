import XCTest

// The lyric line under the song on Now Playing, with word highlight (the demo's first four lines carry
// word times). Screenshot while a timed line is being sung.
final class LyricLineWordsUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    func testLineUnderTheSong() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-ResetLook", "-np.lyricLine", "YES",
                               "-OpenPage", "album:album-1"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        play.tap()
        if !element(app, "nowPlayingBackground").waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(element(app, "nowPlayingLyricLine").waitForExistence(timeout: 30))
        settle()
        Thread.sleep(forTimeInterval: 5)   // past the demo's empty line (0:09 to 0:13)
        attachScreenshot(named: "lyric-line-words")
        // Only the demo's lines from 0:01 to 0:09 and 0:13 to 0:17 have word times: back to the start
        // ("previous" restarts a song past 3 s) and take a few pictures while words light up.
        element(app, "previousButton").tap()
        for n in 1...3 {
            Thread.sleep(forTimeInterval: 1.2)
            attachScreenshot(named: "lyric-line-lit-\(n)")
        }
    }
}
