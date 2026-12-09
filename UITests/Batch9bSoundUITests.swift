import XCTest

// Batch 9b: the "Headphones and sleep" section in Settings: crossfeed and soundbed options show and hide with their toggles.
final class Batch9bSoundUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // Toggles are switches: flip one only when it is not already in the wanted state.
    private func setToggle(_ app: XCUIApplication, _ id: String, on: Bool) {
        let toggle = app.switches[id]
        var tries = 0
        while !toggle.exists && tries < 10 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(toggle.exists, id)
        if (toggle.value as? String == "1") != on { toggle.tap() }
    }

    func testHeadphonesAndSleepSection() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launch()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        // Start from off (earlier runs may have left a value behind).
        setToggle(app, "crossfeedToggle", on: false)
        XCTAssertFalse(element(app, "crossfeedStrengthPicker").exists)
        XCTAssertFalse(element(app, "crossfeedHeadphonesToggle").exists)

        setToggle(app, "crossfeedToggle", on: true)
        XCTAssertTrue(element(app, "crossfeedStrengthPicker").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "crossfeedHeadphonesToggle").exists)

        setToggle(app, "crossfeedToggle", on: false)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "crossfeedStrengthPicker"))
        expectation(for: gone, evaluatedWith: element(app, "crossfeedHeadphonesToggle"))
        waitForExpectations(timeout: 10)

        setToggle(app, "soundbedToggle", on: true)
        XCTAssertTrue(element(app, "soundbedKindPicker").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "soundbedMinutesPicker").exists)

        // Both on for the picture.
        setToggle(app, "crossfeedToggle", on: true)
        XCTAssertTrue(element(app, "crossfeedStrengthPicker").waitForExistence(timeout: 10))
        attach("settings-headphones-sleep")

        // Put both back to off.
        setToggle(app, "crossfeedToggle", on: false)
        setToggle(app, "soundbedToggle", on: false)
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
