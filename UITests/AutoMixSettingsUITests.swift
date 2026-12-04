import XCTest

// Screenshots of the AutoMix settings (Settings > Sound): the default style and each other style.
final class AutoMixSettingsUITests: XCTestCase {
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

    // Opens Settings and scrolls until the AutoMix style picker is on screen.
    private func openAutoMixSettings() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAutoMix"]
        app.launch()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        // Scroll until the last AutoMix option is on screen (the list only builds rows it shows).
        let last = app.switches["automixMobileDataToggle"]
        var tries = 0
        while !(last.exists && last.isHittable) && tries < 12 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(last.isHittable)
        sleep(1)
        return app
    }

    // Shows the page for the current style: where it first lands, then scrolled to the bottom.
    private func shoot(_ app: XCUIApplication, _ name: String) {
        attachScreenshot(named: name)
        app.swipeUp()
        sleep(1)
        attachScreenshot(named: name + "-lower")
        app.swipeDown()
        app.swipeDown()
        sleep(1)
    }

    private func choose(_ app: XCUIApplication, from current: String, to title: String) {
        // The menu picker may not keep its identifier, so also look for the row labelled "Style".
        // The picker row shows the current style name on its right, so find it by that text.
        var picker = element(app, "automixStylePicker")
        if !picker.exists {
            picker = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label != %@", current, "Style")).firstMatch
        }
        var tries = 0
        while !picker.isHittable && tries < 4 { app.swipeDown(); tries += 1 }
        picker.tap()
        let option = app.buttons[title].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 10))
        option.tap()
        sleep(1)
    }

    func testAutoMixStylePages() {
        let app = openAutoMixSettings()
        shoot(app, "automix-smooth")
        choose(app, from: "Smooth", to: "DJ")
        shoot(app, "automix-dj")
        choose(app, from: "DJ", to: "Natural")
        shoot(app, "automix-natural")
    }
}
