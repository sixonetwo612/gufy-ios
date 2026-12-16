import XCTest

// Settings > Downloads > Storage and the "Download quality on mobile data" picker (demo, -FakePlex).
final class StorageUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // Brings a Settings row on screen with Settings search (no swiping, which is slow on CI), unless it
    // already is, then waits until it can be tapped.
    private func jumpTo(_ app: XCUIApplication, _ item: XCUIElement, search: String, id: String) {
        if !(item.exists && item.isHittable) { jumpToSetting(app, search: search, resultId: id) }
        let end = Date().addingTimeInterval(20)
        while !(item.exists && item.isHittable) && Date() < end { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertTrue(item.exists && item.isHittable)
    }

    func testStoragePage() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        // Open the Storage page.
        let link = element(app, "storageLink")
        jumpTo(app, link, search: "storage", id: "downloads.storage")
        sleep(1)
        link.tap()
        XCTAssertTrue(element(app, "storageRow-covers").waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "storageRow-downloads").exists)
        XCTAssertTrue(element(app, "storageClearAll").exists)
        sleep(2)   // let the sizes arrive
        attachScreenshot(named: "storage")

        // Clear the covers and confirm.
        let clear = element(app, "storageClear-covers")
        XCTAssertTrue(clear.isHittable)
        clear.tap()
        // The dialog's own button has an identifier; the label "Clear" also matches the rows' buttons.
        let confirm = element(app, "storageClearConfirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        sleep(2)
        XCTAssertTrue(element(app, "storageRow-covers").waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "storageClear-covers").exists)
    }

    // A test of its own: in one test with the Storage page it ran 107-140 s on CI and hit the 3-minute
    // limit on a slow runner (run 48883993194).
    func testMobileQualityPicker() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        // Turn "Use mobile data" on and look for the quality picker.
        let toggle = app.switches["downloadMobileDataToggle"]
        jumpTo(app, toggle, search: "use mobile data", id: "downloads.mobileData")
        let wasOn = (toggle.value as? String) == "1"
        if !wasOn {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        let picker = element(app, "downloadMobileQualityPicker")
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        jumpTo(app, picker, search: "download quality mobile", id: "downloads.mobileQuality")
        attachScreenshot(named: "download-quality")

        // Put the switch back the way it was.
        if !wasOn {
            let again = app.switches["downloadMobileDataToggle"]
            jumpTo(app, again, search: "use mobile data", id: "downloads.mobileData")
            again.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
    }
}
