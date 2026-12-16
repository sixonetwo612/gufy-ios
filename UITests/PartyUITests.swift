import XCTest

// The party screens in the demo (-FakePlex -FakeParty): a made-up party ABC234 hosted by "vin", with 3 guests and 4 songs. No network.
final class PartyUITests: XCTestCase {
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
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeParty"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        return app
    }

    // Brings the Party card on the Home page into view.
    private func showCard(_ app: XCUIApplication) {
        let card = element(app, "partyEntry")
        for _ in 0..<6 where !card.exists || !card.isHittable { app.swipeUp() }
        XCTAssertTrue(card.waitForExistence(timeout: 10))
    }

    func testHostScreen() {
        let app = launch()
        showCard(app)
        let start = app.buttons["partyStart"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(element(app, "partyCode").waitForExistence(timeout: 20))
        XCTAssertEqual(element(app, "partyCode").label, "ABC234")
        XCTAssertTrue(element(app, "partyQR").exists)
        XCTAssertTrue(element(app, "partyQueue").exists)
        XCTAssertTrue(element(app, "partyEnd").exists)
        attachScreenshot(named: "40 party host")
    }

    func testGuestScreenAndVote() {
        let app = launch()
        showCard(app)
        let join = app.buttons["partyJoinEntry"].firstMatch
        XCTAssertTrue(join.waitForExistence(timeout: 10))
        join.tap()
        let field = app.textFields["partyJoinCode"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("ABC234")
        app.buttons["partyJoin"].firstMatch.tap()
        let vote = app.buttons["partyVote_4"].firstMatch
        XCTAssertTrue(vote.waitForExistence(timeout: 20))
        attachScreenshot(named: "40b party guest")
        let before = Int(vote.value as? String ?? "") ?? -1
        vote.tap()
        let up = NSPredicate(format: "value == %@", String(before + 1))
        expectation(for: up, evaluatedWith: app.buttons["partyVote_4"].firstMatch)
        waitForExpectations(timeout: 10)
    }
}
