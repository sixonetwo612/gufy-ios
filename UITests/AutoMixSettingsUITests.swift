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
        while !(last.exists && last.isHittable) && tries < 30 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(last.isHittable)
        sleep(1)
        return app
    }

    // Scrolls the list a little (a third of the screen) so rows are not skipped over.
    private func nudge(_ app: XCUIApplication, up: Bool) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.7 : 0.3))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.4 : 0.6))
        from.press(forDuration: 0.1, thenDragTo: to)
    }

    // Shows the page for the current style: where it first lands, then a little lower.
    private func shoot(_ app: XCUIApplication, _ name: String) {
        attachScreenshot(named: name)
        nudge(app, up: true)
        sleep(1)
        attachScreenshot(named: name + "-lower")
    }

    // The Style row: by identifier, or by its title or its current value.
    private func stylePicker(_ app: XCUIApplication, current: String) -> XCUIElement {
        let byId = element(app, "automixStylePicker")
        if byId.exists { return byId }
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Style' OR value == %@ OR label == %@", current, current)).firstMatch
    }

    private func choose(_ app: XCUIApplication, from current: String, to title: String) {
        var tries = 0
        // The row must sit clear of the navigation bar (top) and the screen bottom: a row half hidden
        // under the bar still counts as "hittable", but a tap there lands on the bar and does nothing.
        func comfortable() -> Bool {
            let picker = stylePicker(app, current: current)
            guard picker.exists && picker.isHittable else { return false }
            return picker.frame.minY > 150 && picker.frame.maxY < app.frame.height - 100
        }
        while !comfortable() && tries < 20 {
            nudge(app, up: false)
            tries += 1
        }
        let picker = stylePicker(app, current: current)
        XCTAssertTrue(picker.exists && picker.isHittable)
        picker.tap()
        let option = app.buttons[title].firstMatch
        if !option.waitForExistence(timeout: 5) {
            // The menu did not open (or closed again): open it once more.
            print("DEBUGTREE " + app.debugDescription)
            picker.tap()
        }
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
