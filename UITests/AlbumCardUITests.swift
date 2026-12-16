import XCTest

// The "About this album" card at the bottom of the More sheet, in the demo (-FakePlex).
final class AlbumCardUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons[name].firstMatch.tap() }
    }

    func testAboutAlbumCardShowsInMoreSheet() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))

        app.buttons["moreButton"].firstMatch.tap()
        let sheet = element(app, "nowPlayingMore")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))

        // Scroll down until the card is on screen.
        let card = element(app, "aboutAlbumCard")
        var tries = 0
        while !(card.exists && card.isHittable) && tries < 6 {
            sheet.swipeUp()
            tries += 1
        }
        XCTAssertTrue(card.waitForExistence(timeout: 10))

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "about-album-card"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
