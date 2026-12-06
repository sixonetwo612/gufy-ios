import XCTest

// Play one album, then another; the first one must be listed under Queue > menu > Earlier queues and come back on tap.
final class EarlierQueuesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Open an album page and play it from its Play button.
    private func playAlbum(_ app: XCUIApplication, cellIndex: Int) {
        let inBar = app.tabBars.buttons["Albums"]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons["Albums"].firstMatch.tap() }
        let cell = app.descendants(matching: .any).matching(identifier: "albumCell").element(boundBy: cellIndex)
        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        cell.tap()
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 30))
        play.tap()
    }

    func testEarlierQueueComesBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "album:album-0"]
        app.launch()

        // First album: from the opened page.
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        play.tap()
        let mini = element(app, "miniPlayerTitle")
        XCTAssertTrue(mini.waitForExistence(timeout: 30))
        let firstSong = mini.label

        // Second album: go back to the album list and play another one.
        app.navigationBars.buttons.firstMatch.tap()
        playAlbum(app, cellIndex: 1)
        let changed = NSPredicate(format: "label != %@", firstSong)
        expectation(for: changed, evaluatedWith: element(app, "miniPlayerTitle"))
        waitForExpectations(timeout: 30)

        // Queue page > menu > Earlier queues.
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        let queueButton = app.buttons["queueButton"].firstMatch
        XCTAssertTrue(queueButton.waitForExistence(timeout: 30))
        queueButton.tap()
        let menu = element(app, "queueMenu")
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        let earlier = element(app, "queueEarlier")
        XCTAssertTrue(earlier.waitForExistence(timeout: 10))
        earlier.tap()

        let row = app.buttons.matching(identifier: "earlierQueueRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()

        // The first album plays again: Now Playing shows its first song.
        let title = element(app, "nowPlayingTitle")
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        let back = NSPredicate(format: "label == %@", firstSong)
        expectation(for: back, evaluatedWith: title)
        waitForExpectations(timeout: 30)
    }
}
