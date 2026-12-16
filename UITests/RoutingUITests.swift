import XCTest

// Opens the app straight onto a page (as a tapped Spotlight result would) with the
// fake library, and attaches a screenshot of the page.
final class RoutingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", page]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // "album-0" is the first fake album, "Night Orchard" by Aurora Vale.
    func testOpenAlbum() {
        let app = launch(page: "album:album-0")
        XCTAssertTrue(element(app, "albumTitle").waitForExistence(timeout: 60))
        sleep(2)
        attachScreenshot(named: "24-open-album")
    }

    func testOpenArtist() {
        let app = launch(page: "artist:Aurora Vale")
        XCTAssertTrue(element(app, "artistSummary").waitForExistence(timeout: 60))
        sleep(2)
        attachScreenshot(named: "24b-open-artist")
    }
}
