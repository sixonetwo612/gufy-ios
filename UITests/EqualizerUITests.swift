import XCTest

// The equalizer pages in the demo: Settings -> Equalizer, then the headphone search.
final class EqualizerUITests: XCTestCase {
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

    func testEqualizerPages() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        jumpToSetting(app, search: "equalizer", resultId: "sound.equalizer")
        let link = app.buttons["equalizerLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()

        XCTAssertTrue(app.navigationBars["Equalizer"].waitForExistence(timeout: 10))
        let toggle = app.switches["eqToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        if (toggle.value as? String) != "1" { toggle.tap() }

        let bass = app.buttons["eqPreset-Bass boost"]
        XCTAssertTrue(bass.waitForExistence(timeout: 10))
        bass.tap()
        sleep(1)
        attachScreenshot(named: "27-equalizer")

        // The preamp can go above 0 dB: pushing the slider to its top shows the limiter line.
        let preamp = element(app, "eqPreamp")
        var down = 0
        while !preamp.isHittable && down < 6 { app.swipeUp(); down += 1 }
        XCTAssertTrue(preamp.waitForExistence(timeout: 10))
        preamp.adjust(toNormalizedSliderPosition: 1.0)
        XCTAssertTrue(element(app, "eqPreampLimiterHint").waitForExistence(timeout: 10))

        let phones = element(app, "eqHeadphones")
        var more = 0
        while !phones.isHittable && more < 4 { app.swipeUp(); more += 1 }
        phones.tap()

        XCTAssertTrue(app.navigationBars["Headphones"].waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "autoeqSearch").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "autoeqResult").waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "27b-autoeq-search")
    }
}
