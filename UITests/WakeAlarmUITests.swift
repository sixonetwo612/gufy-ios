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
        app.launch()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        let link = app.buttons["wakeAlarmLink"]
        var tries = 0
        while !link.isHittable && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(link.waitForExistence(timeout: 10))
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
