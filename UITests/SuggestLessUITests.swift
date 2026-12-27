import XCTest

// Holds a song back from its menu, sees it under Settings > Held back and puts it back.
final class SuggestLessUITests: XCTestCase {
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

    func testHoldBackASongAndPutItBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", "playlist:p1"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()

        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 90))
        row.press(forDuration: 1.0)
        let never = app.buttons["Never suggest"].firstMatch
        XCTAssertTrue(never.waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Suggest less"].firstMatch.exists)
        attachScreenshot(named: "suggest-menu")
        never.tap()
        XCTAssertTrue(element(app, "undoBanner").waitForExistence(timeout: 20))
        attachScreenshot(named: "suggest-undo")

        // Back out of the playlist, then Home has the Settings button.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(element(app, "newPlaylist").waitForExistence(timeout: 30))
        let home = app.tabBars.buttons["Home"]
        if home.waitForExistence(timeout: 5) { home.tap() } else { app.buttons["Home"].firstMatch.tap() }
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 30))
        settings.tap()
        jumpToSetting(app, search: "held back", resultId: "playback.heldBack")
        let link = element(app, "heldBackLink")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()

        XCTAssertTrue(element(app, "heldBackRow").waitForExistence(timeout: 20))
        attachScreenshot(named: "suggest-held-back")
        element(app, "heldBackRemove").tap()
        XCTAssertTrue(element(app, "heldBackEmpty").waitForExistence(timeout: 20))
        attachScreenshot(named: "suggest-held-back-empty")
    }
}
