import XCTest

// Search by mood or tempo chip and inside lyrics, on the demo library (-FakePlex).
// The demo songs get made-up traits from their id (50 songs: 6 are Calm, 13 are Fast), and every
// demo song has the same built-in lyrics.
final class SearchTraitsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func openSearch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        let inBar = app.tabBars.buttons["Search"]
        if inBar.waitForExistence(timeout: 10) { inBar.tap() } else { app.buttons["Search"].firstMatch.tap() }
        XCTAssertTrue(element(app, "searchField").waitForExistence(timeout: 10))
        return app
    }

    // A mood chip alone lists every song of that mood, with the small traits line.
    func testMoodChipNarrowsResults() {
        let app = openSearch()
        element(app, "chipMood").tap()
        XCTAssertTrue(app.buttons["Calm"].waitForExistence(timeout: 5))
        app.buttons["Calm"].tap()
        let count = element(app, "searchFilterCount")
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "6 songs")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "Calm")).firstMatch.exists)
        attachScreenshot(named: "search-mood-chip")
    }

    // A tempo chip with no text lists the songs in that band.
    func testTempoChipWithEmptyTextListsSongs() {
        let app = openSearch()
        element(app, "chipTempo").tap()
        XCTAssertTrue(app.buttons["Fast"].waitForExistence(timeout: 5))
        app.buttons["Fast"].tap()
        let count = element(app, "searchFilterCount")
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "13 songs")
        XCTAssertTrue(element(app, "trackRow").exists)
        attachScreenshot(named: "search-tempo-chip")
    }

    // A word from the lyrics finds songs in the Lyrics section, with the matching line.
    func testLyricWordFindsSong() {
        let app = openSearch()
        let field = element(app, "searchField")
        field.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { field.tap() }
        field.typeText("harbor knew")
        XCTAssertTrue(element(app, "lyricsHeader").waitForExistence(timeout: 10))
        let line = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "harbor knew your name")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        attachScreenshot(named: "search-lyrics")
    }
}
