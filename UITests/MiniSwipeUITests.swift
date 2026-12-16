import XCTest

// Swiping the mini player: left goes to the next song, right does not open Now Playing.
final class MiniSwipeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSwipeMiniPlayer() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))

        // Play the first song of an album (the demo albums have several songs).
        let inBar = app.tabBars.buttons["Albums"]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons["Albums"].firstMatch.tap() }
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()

        let title = element(app, "miniPlayerTitle")
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        let first = title.label

        // Swipe left on the mini player: the song changes.
        let mini = app.buttons["miniPlayerOpen"].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        mini.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: mini.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
        let changed = NSPredicate(format: "label != %@", first)
        expectation(for: changed, evaluatedWith: element(app, "miniPlayerTitle"))
        waitForExpectations(timeout: 15)

        // Swipe right: Now Playing must not open.
        mini.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: mini.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        sleep(2)
        XCTAssertFalse(element(app, "nowPlayingTitle").exists, "a swipe must not open Now Playing")
    }
}
