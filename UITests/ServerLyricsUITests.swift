import XCTest

// The Search "Lyrics in your library" section on the demo library (-FakePlex): a made-up server answer, no network.
final class ServerLyricsUITests: XCTestCase {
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

    func testServerLyricsSectionShowsForLove() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        let inBar = app.tabBars.buttons["Search"]
        if inBar.waitForExistence(timeout: 10) { inBar.tap() } else { app.buttons["Search"].firstMatch.tap() }
        let field = element(app, "searchField")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("love")
        XCTAssertTrue(element(app, "serverLyricsHeader").waitForExistence(timeout: 15))
        attachScreenshot(named: "41 server lyrics")
    }
}
