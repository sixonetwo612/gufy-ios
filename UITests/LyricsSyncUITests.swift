import XCTest

// Lyrics sync: open Sync on the lyrics page, nudge + twice, then Reset.
final class LyricsSyncUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSyncNudgeAndReset() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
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
        let lyricsButton = app.buttons["lyricsButton"].firstMatch
        XCTAssertTrue(lyricsButton.waitForExistence(timeout: 30))
        lyricsButton.tap()
        XCTAssertTrue(element(app, "lyricsScroll").waitForExistence(timeout: 30))

        let syncButton = element(app, "lyricsSyncButton")
        XCTAssertTrue(syncButton.waitForExistence(timeout: 30))
        syncButton.tap()
        let label = element(app, "lyricsSyncLabel")
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        // Start from a clean song, whatever an earlier run left behind.
        element(app, "lyricsSyncReset").tap()
        XCTAssertEqual(label.label, "In sync")
        let plus = element(app, "lyricsSyncPlus")
        plus.tap()
        plus.tap()
        XCTAssertEqual(label.label, "0.2 s later")
        element(app, "lyricsSyncReset").tap()
        XCTAssertEqual(label.label, "In sync")
    }
}
