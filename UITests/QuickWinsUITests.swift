import XCTest

// Phase 12 quick wins on the demo library: swipe a song to queue it (and the Undo banner),
// pinch the album grid, and the recent searches. Only that things show up is checked here;
// whether the queue really changes is covered by the playback tests.
final class QuickWinsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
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

    // Swiping a song row to the right shows "Play next" and "Play last"; tapping one shows the banner.
    func testSwipeSongShowsQueueButtonsAndUndoBanner() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()

        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)

        let playNext = element(app, "playNextButton")
        XCTAssertTrue(playNext.waitForExistence(timeout: 10), "swiping a song should show Play next")
        XCTAssertTrue(element(app, "playLastButton").exists)
        attachScreenshot(named: "quickwin-swipe-buttons")

        playNext.tap()
        XCTAssertTrue(element(app, "undoBanner").waitForExistence(timeout: 10), "the Undo banner should show")
        attachScreenshot(named: "quickwin-undo-banner")
    }

    // Pinching in on the album grid puts more albums across.
    func testPinchChangesAlbumColumns() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Albums")
        let cell = element(app, "albumCell")
        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        let before = cell.frame.width
        attachScreenshot(named: "quickwin-grid-before")

        // Pinch on one cover, so both fingers stay inside the grid (a pinch on the whole scroll
        // view starts its fingers on the tab bar and switches tab).
        cell.pinch(withScale: 0.5, velocity: -1)
        sleep(1)
        attachScreenshot(named: "quickwin-grid-after")
        XCTAssertTrue(element(app, "albumCell").waitForExistence(timeout: 10), "the grid should still be showing")
        let after = element(app, "albumCell").frame.width
        XCTAssertNotEqual(before, after, "pinching in should make the covers narrower (more columns)")
    }

    // After a search, the empty search field lists it under recent searches.
    func testRecentSearchesShowWhenFieldIsEmpty() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        tapTab(app, "Search")
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("mono\n")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        XCTAssertTrue(element(app, "recentSearch").waitForExistence(timeout: 10), "the search should be listed")
        XCTAssertTrue(element(app, "recentClear").exists)
        attachScreenshot(named: "quickwin-recent-searches")
    }
}
