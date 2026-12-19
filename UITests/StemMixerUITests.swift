import XCTest

// The mixer in the demo (-FakePlex): the sheet opens from Now Playing, "No voice" sets Voice to 0%.
final class StemMixerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) {
            inBar.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
    }

    func testMixerNoVoice() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))

        app.buttons["moreButton"].firstMatch.tap()
        let button = element(app, "stemMixerButton")
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(element(app, "stemMixerSheet").waitForExistence(timeout: 15))
        for id in ["stemVoice", "stemDrums", "stemBass", "stemOther"] {
            XCTAssertTrue(element(app, id).waitForExistence(timeout: 10), id)
        }
        attachScreenshot(named: "stem-mixer")

        element(app, "stemPresetNoVoice").tap()
        let voice = element(app, "stemVoice")
        let zero = NSPredicate(format: "value == %@", "0%")
        expectation(for: zero, evaluatedWith: voice)
        waitForExpectations(timeout: 10)
        attachScreenshot(named: "stem-mixer-no-voice")

        element(app, "stemReset").tap()
        let full = NSPredicate(format: "value == %@", "100%")
        expectation(for: full, evaluatedWith: voice)
        waitForExpectations(timeout: 10)

        app.swipeDown()
    }

    // Stage on (fixed head, no AirPods needed): Recenter shows up and can be tapped, then Stage goes off again.
    func testStageSwitchAndRecenter() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeHead"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()

        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 30))
        tapTab(app, "Albums")
        let albumCell = element(app, "albumCell")
        XCTAssertTrue(albumCell.waitForExistence(timeout: 30))
        albumCell.tap()
        let row = app.buttons.matching(identifier: "trackRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        app.buttons["miniPlayerOpen"].firstMatch.tap()
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 30))

        app.buttons["moreButton"].firstMatch.tap()
        let button = element(app, "stemMixerButton")
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(element(app, "stemMixerSheet").waitForExistence(timeout: 15))

        let stage = element(app, "stemStage")
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "stemRecenter").exists)
        stage.tap()
        let recenter = element(app, "stemRecenter")
        XCTAssertTrue(recenter.waitForExistence(timeout: 10))
        attachScreenshot(named: "stem-mixer-stage-on")
        recenter.tap()
        XCTAssertTrue(recenter.exists)

        stage.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: recenter)
        waitForExpectations(timeout: 10)

        app.swipeDown()
    }
}
