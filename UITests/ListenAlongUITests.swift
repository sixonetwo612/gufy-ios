import XCTest

// Listen along in the demo (-FakeFriends -FakePlex): join the made-up friend "ana" by code, react, look at Now Playing.
final class ListenAlongUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testJoinReactAndNowPlaying() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakeFriends", "-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))

        let entry = element(app, "listenAlongEntry")
        var tries = 0
        while !entry.exists && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()

        let field = element(app, "listenCodeField")
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("ABC234")
        let join = app.buttons["listenJoinButton"]
        XCTAssertTrue(join.waitForExistence(timeout: 10))
        join.tap()

        let status = element(app, "listenStatus")
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        XCTAssertEqual(status.label, "Listening with ana")
        shot("9c-listen-along")

        let fire = app.buttons["react-fire"]
        XCTAssertTrue(fire.waitForExistence(timeout: 10))
        fire.tap()
        XCTAssertTrue(app.buttons["listenLeaveButton"].exists)

        // Best effort: Now Playing with the reactions floating (ana reacts every 6 s).
        app.swipeDown()
        let open = app.buttons["miniPlayerOpen"].firstMatch
        if open.waitForExistence(timeout: 20) {
            open.tap()
            _ = element(app, "nowPlayingTitle").waitForExistence(timeout: 20)
            sleep(8)
            shot("9c-reactions")
        }
    }
}
