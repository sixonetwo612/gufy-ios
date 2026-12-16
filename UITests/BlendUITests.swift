import XCTest

// Batch 9c: Blends on Home with made-up friends: the shelf, a blend page, and Play.
final class BlendUITests: XCTestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = name; s.lifetime = .keepAlways; add(s)
    }

    func testBlendShelfPageAndPlay() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeFriends"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        let shelf = element(app, "blendsShelf")
        var tries = 0
        while !shelf.exists && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(shelf.waitForExistence(timeout: 10))
        let tile = app.buttons["blendTile-b-ana"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "blendJoin-b-bo").exists)
        XCTAssertTrue(element(app, "newBlendButton").exists)
        shot("9c-blends-shelf")
        tile.tap()
        XCTAssertTrue(app.staticTexts["Taste match 72%"].waitForExistence(timeout: 15))
        shot("9c-blend-page")
        let play = app.buttons["blendPlayButton"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
    }
}
