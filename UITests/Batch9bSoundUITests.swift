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
        // Rows off screen are not in the tree: look downwards, then back upwards.
        var tries = 0
        while !toggle.exists && tries < 8 { app.swipeUp(); tries += 1 }
        tries = 0
        while !toggle.exists && tries < 16 { app.swipeDown(); tries += 1 }
        XCTAssertTrue(toggle.exists, id)
        if (toggle.value as? String == "1") != on {
            // Tap the switch itself at the right edge of the row, not the label.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        }
    }

    // Rows below the screen are not in the tree yet: scroll down until the row shows up.
    private func reveal(_ app: XCUIApplication, _ id: String) -> Bool {
        if element(app, id).waitForExistence(timeout: 5) { return true }
        var tries = 0
        while !element(app, id).exists && tries < 6 { app.swipeUp(); tries += 1 }
        tries = 0
        while !element(app, id).exists && tries < 12 { app.swipeDown(); tries += 1 }
        return element(app, id).exists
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
        XCTAssertTrue(reveal(app, "crossfeedStrengthPicker"), "crossfeedStrengthPicker")
        XCTAssertTrue(reveal(app, "crossfeedHeadphonesToggle"))

        setToggle(app, "crossfeedToggle", on: false)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "crossfeedStrengthPicker"))
        expectation(for: gone, evaluatedWith: element(app, "crossfeedHeadphonesToggle"))
        waitForExpectations(timeout: 10)

        setToggle(app, "soundbedToggle", on: true)
        XCTAssertTrue(reveal(app, "soundbedKindPicker"), "soundbedKindPicker")
        XCTAssertTrue(reveal(app, "soundbedMinutesPicker"))

        // Both on for the picture.
        setToggle(app, "crossfeedToggle", on: true)
        XCTAssertTrue(reveal(app, "crossfeedStrengthPicker"), "crossfeedStrengthPicker")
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
