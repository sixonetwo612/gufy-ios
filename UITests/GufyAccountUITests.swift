import XCTest

// The Gufy server page in the demo: Settings -> Gufy server shows the signed-out form.
final class GufyAccountUITests: XCTestCase {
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

    func testGufyAccountPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launch()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        let link = element(app, "gufyAccountLink")
        var tries = 0
        // Settings has grown (Batch 8 added about ten rows), so allow plenty of swipes.
        while !(link.exists && link.isHittable) && tries < 34 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()

        XCTAssertTrue(app.navigationBars["Gufy server"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["gufySignIn"].waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "gufyHomeField").exists)
        XCTAssertTrue(app.buttons["gufyCreateAccount"].exists)
        sleep(1)
        attachScreenshot(named: "26-gufy-account")
    }
}
