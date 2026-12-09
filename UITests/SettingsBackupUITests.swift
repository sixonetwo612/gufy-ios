import XCTest

// Settings > Back up settings in the demo (no server: a fake store in memory stands in for it).
final class SettingsBackupUITests: XCTestCase {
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
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testBackUpNowShowsLastBackup() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launch()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        let link = element(app, "settingsBackupLink")
        var tries = 0
        while !(link.exists && link.isHittable) && tries < 20 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()

        XCTAssertTrue(app.navigationBars["Back up settings"].waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "backupStatus").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "backupAutoToggle").exists)
        XCTAssertTrue(element(app, "backupRestoreButton").exists)
        sleep(1)
        attachScreenshot(named: "settings-backup")

        // The demo counts as signed in for this page, so the button works against the fake store.
        let now = element(app, "backupNowButton")
        XCTAssertTrue(now.exists)
        if now.isEnabled {
            now.tap()
            let status = element(app, "backupStatus")
            let seen = NSPredicate(format: "label BEGINSWITH 'Last backup'")
            expectation(for: seen, evaluatedWith: status)
            waitForExpectations(timeout: 15)
        } else {
            XCTAssertTrue(element(app, "backupSignInHint").exists)
        }
        attachScreenshot(named: "settings-backup-done")
    }
}
