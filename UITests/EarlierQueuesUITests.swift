import XCTest

// Play one album, then another; the first one must be listed under Queue > menu > Earlier queues and come back on tap.
final class EarlierQueuesUITests: XCTestCase {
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
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))

        // First album.
        playAlbum(app, cellIndex: 0)
        let mini = element(app, "miniPlayerTitle")
        XCTAssertTrue(mini.waitForExistence(timeout: 30))
        let firstSong = mini.label

        // Second album: the Albums tab again (back to the list), then play another one.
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
        attachScreenshot(named: "43-earlier-queues")
        row.tap()

        // The first album plays again: Now Playing shows its first song.
        let title = element(app, "nowPlayingTitle")
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        let back = NSPredicate(format: "label == %@", firstSong)
        expectation(for: back, evaluatedWith: title)
        waitForExpectations(timeout: 30)
    }
}
