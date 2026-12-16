import XCTest

// The wake-up alarm pages in the demo: Settings -> Wake-up alarm, then the editor.
final class WakeAlarmUITests: XCTestCase {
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

    func testWakeAlarmPages() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        // Settings search instead of swiping down the long list (slow on CI; a swipe crashed Apple's accessibility code).
        let link = app.buttons["wakeAlarmLink"]
        if !(link.exists && link.isHittable) { jumpToSetting(app, search: "wake alarm", resultId: "alarm.wake") }
        let end = Date().addingTimeInterval(20)
        while !(link.exists && link.isHittable) && Date() < end { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertTrue(link.exists && link.isHittable)
        link.tap()

        XCTAssertTrue(app.navigationBars["Wake-up alarm"].waitForExistence(timeout: 10))
        let add = app.buttons["addAlarm"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "25-wake-alarm")

        add.tap()
        let save = app.buttons["alarmSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "25b-wake-editor")
        save.tap()
        // The sheet closes and the page is back.
        XCTAssertTrue(app.buttons["addAlarm"].waitForExistence(timeout: 10))
    }
}
