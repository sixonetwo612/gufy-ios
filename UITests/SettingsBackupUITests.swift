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
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()

        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        let link = element(app, "settingsBackupLink")
        // Jump with Settings search: swiping down the long list is slow on CI (both tries hit the
        // 3-minute limit in run 48883993194).
        jumpToSetting(app, search: "back up settings", resultId: "server.backup")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        sleep(1)   // let the jump's scroll settle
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
