import XCTest

// Samples and credits in the demo (-FakePlex -FakeSamples): open Song info, tap the row, see each group.
final class SongLinksUITests: XCTestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSongInfoShowsTheFakeSamplesAndCredits() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeSamples"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s
        app.launch()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        let inBar = app.tabBars.buttons["Albums"]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
        } else {
            app.buttons["Albums"].firstMatch.tap()
        }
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
        let info = element(app, "songInfoButton")
        XCTAssertTrue(info.waitForExistence(timeout: 10))
        info.tap()
        XCTAssertTrue(element(app, "songInfoTempo").waitForExistence(timeout: 20))

        let ask = element(app, "songLinksAsk")
        scroll(app, to: ask)
        ask.tap()
        XCTAssertTrue(element(app, "songLink.Paper Lantern").waitForExistence(timeout: 10))
        scroll(app, to: element(app, "songLink.Paper Lantern"))
        attachScreenshot(named: "song-links")
        for id in ["songLink.Paper Lantern", "songLink.Borrowed Light", "songLink.First Lantern",
                   "songLink.Lantern Again 1", "songLinksShowAll.Covered by", "songCredit.Producers"] {
            scroll(app, to: element(app, id))
        }
    }

    // Swipes up until the element can be tapped.
    private func scroll(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<12 where !(target.exists && target.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(target.exists, "Not found: \(target)")
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
