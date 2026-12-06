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

    // Scrolls until the element can be tapped.
    private func scrollTo(_ app: XCUIApplication, _ item: XCUIElement) {
        var tries = 0
        while !(item.exists && item.isHittable) && tries < 14 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(item.exists && item.isHittable)
    }

    func testStoragePageAndMobileQuality() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launch()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()

        // Open the Storage page.
        let link = element(app, "storageLink")
        scrollTo(app, link)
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
        let confirm = app.buttons["Clear"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        sleep(2)
        XCTAssertTrue(element(app, "storageRow-covers").waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "storageClear-covers").exists)

        // Back to Settings: turn "Use mobile data" on and look for the quality picker.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let toggle = app.switches["downloadMobileDataToggle"]
        scrollTo(app, toggle)
        let wasOn = (toggle.value as? String) == "1"
        if !wasOn {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        let picker = element(app, "downloadMobileQualityPicker")
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        scrollTo(app, picker)
        attachScreenshot(named: "download-quality")

        // Put the switch back the way it was.
        if !wasOn {
            let again = app.switches["downloadMobileDataToggle"]
            scrollTo(app, again)
            again.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
    }
}
