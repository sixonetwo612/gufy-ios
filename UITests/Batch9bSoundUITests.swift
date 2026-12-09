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
        while !(toggle.exists && toggle.isHittable) && tries < 8 { app.swipeUp(); tries += 1 }
        tries = 0
        while !(toggle.exists && toggle.isHittable) && tries < 16 { app.swipeDown(); tries += 1 }
        XCTAssertTrue(toggle.exists, id)
        // Let the list stop moving, then tap the switch itself at the row's right side; tap once more if it missed.
        Thread.sleep(forTimeInterval: 1.5)
        let want = on ? "1" : "0"
        for _ in 0..<2 where toggle.exists && (toggle.value as? String) != want {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: toggle)
            _ = XCTWaiter().wait(for: [done], timeout: 4)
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
