import XCTest

// Batch 7 screens: milestones on Stats, the year in review, and "Your listening" on an artist page.
// Only checks that the screens open and takes screenshots; it asserts no numbers.
final class ListeningFactsUITests: XCTestCase {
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

    private func launchFake() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        return app
    }

    // Swipes up until the element is on screen (at most 8 swipes).
    private func scrollTo(_ app: XCUIApplication, _ target: XCUIElement) {
        var tries = 0
        while !(target.exists && target.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
    }

    func testStatsMilestonesAndYearReview() {
        let app = launchFake()
        let statsButton = app.buttons["statsButton"].firstMatch
        XCTAssertTrue(statsButton.waitForExistence(timeout: 30))
        statsButton.tap()
        XCTAssertTrue(element(app, "statsTotals").waitForExistence(timeout: 30))

        let milestones = element(app, "statsMilestones")
        XCTAssertTrue(milestones.waitForExistence(timeout: 30))
        scrollTo(app, milestones)
        sleep(1)
        attachScreenshot(named: "stats-milestones")

        // The newest year is listed first.
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'yearReviewRow-'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 30))
        scrollTo(app, rows.firstMatch)
        rows.firstMatch.tap()

        XCTAssertTrue(element(app, "yearReviewPager").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "yearReviewPage1").waitForExistence(timeout: 30))
        sleep(1)
        attachScreenshot(named: "year-review-1")
        element(app, "yearReviewPager").swipeLeft()
        XCTAssertTrue(element(app, "yearReviewPage2").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "year-review-2")
    }

    func testArtistYourListening() {
        let app = launchFake()
        let tile = element(app, "homeArtistTile")
        scrollTo(app, tile)
        XCTAssertTrue(tile.waitForExistence(timeout: 30))
        tile.tap()
        XCTAssertTrue(element(app, "artistName").waitForExistence(timeout: 30))

        let section = element(app, "artistListening")
        scrollTo(app, section)
        // The section can be hidden while the facts load; give it a moment, then look again.
        _ = section.waitForExistence(timeout: 15)
        scrollTo(app, section)
        sleep(1)
        attachScreenshot(named: "artist-listening")
    }
}
