import XCTest

// Search in Settings: open it, type "equalizer", tap the result and the list scrolls to that row.
final class SettingsSearchUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSearchJumpsToEqualizer() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        let searchButton = element(app, "settingsSearchButton")
        XCTAssertTrue(searchButton.waitForExistence(timeout: 10))
        searchButton.tap()

        let field = element(app, "settingsSearchField")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()  // a placeholder button; the tap swaps in the real TextField
        let input = app.textFields["settingsSearchField"]
        XCTAssertTrue(input.waitForExistence(timeout: 20))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
        input.typeText("equalizer")

        let result = element(app, "settingsSearchResult-sound.equalizer")
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        attach("settings-search")
        result.tap()

        let link = app.buttons["equalizerLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        let hittable = NSPredicate(format: "isHittable == true")
        expectation(for: hittable, evaluatedWith: link)
        waitForExpectations(timeout: 15)
        attach("settings-search-jumped")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
