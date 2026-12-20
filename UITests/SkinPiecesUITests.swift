import XCTest

// The Chain album page's "Pieces from this era" strip. Album-1 has three pieces; album-0 only a logo.
final class SkinPiecesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        return app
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

    func testChainAlbumShowsPiecesStrip() {
        let app = launch(["-look.skin", "chain", "-OpenPage", "album:album-1"])
        XCTAssertTrue(element(app, "skin.album.chain").waitForExistence(timeout: 60))
        // The art arrives a little after the page, so the strip can show up late.
        XCTAssertTrue(element(app, "chainPieces").waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Pieces from this era"].exists)
        XCTAssertTrue(element(app, "chainPiece.0").exists)
        XCTAssertTrue(element(app, "chainPiece.1").exists)
        XCTAssertTrue(element(app, "chainPiece.2").exists)
        XCTAssertEqual(element(app, "chainPiece.0").label, "Teal charm, 2021")
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(named: "skin-chain-pieces")
    }

    func testChainAlbumWithoutPiecesHasNoStrip() {
        let app = launch(["-look.skin", "chain", "-OpenPage", "album:album-0"])
        XCTAssertTrue(element(app, "skin.album.chain").waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        XCTAssertFalse(element(app, "chainPieces").exists)
    }
}
