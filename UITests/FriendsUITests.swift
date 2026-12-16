import XCTest

// Batch 9c (B1): with -FakeFriends the Home shelf shows made-up friends, and Settings > Friends can add people.
final class FriendsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakeFriends", "-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    func testShelfShowsFriends() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        let card = element(app, "friendCard-ana")
        var tries = 0
        while !card.exists && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "friendsShelf").exists)
        shot("9c-friends-shelf")
    }

    func testAddFriendInSettings() {
        let app = launch()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        jumpToSetting(app, search: "friends", resultId: "friends.list")
        let link = element(app, "friendsListLink")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()

        let field = app.textFields["addFriendField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("dee")
        app.buttons["addFriendSubmit"].tap()
        XCTAssertTrue(element(app, "friendRow-dee").waitForExistence(timeout: 10))

        field.tap()
        field.typeText("nobody")
        app.buttons["addFriendSubmit"].tap()
        XCTAssertTrue(app.staticTexts["No one is called nobody"].waitForExistence(timeout: 10))
        shot("9c-friends-list")
    }
}
