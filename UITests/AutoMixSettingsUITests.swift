import XCTest

// Screenshots of the AutoMix settings (Settings > Sound): the default style and each other style.
final class AutoMixSettingsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 240      // the most the CI settings allow (the default there is 3 minutes)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // Opens Settings and jumps to the AutoMix style picker.
    private func openAutoMixSettings() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAutoMix"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        // Jump to the Style row with Settings search (no swiping, which is slow on CI). It lands at the top
        // with the last AutoMix option a few rows under it (the list only builds rows it shows).
        jumpToSetting(app, search: "style automix", resultId: "sound.style")
        let last = app.switches["automixMobileDataToggle"]
        if !last.waitForExistence(timeout: 20) { attachTree(app, named: "no-mobile-data-toggle") }
        XCTAssertTrue(last.exists && last.isHittable)
        waitUntilSteady(last)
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
        waitUntilSteady(app.switches["automixMobileDataToggle"])
        attachScreenshot(named: name + "-lower")
    }

    // The Style row: by identifier, or by its title or its current value.
    private func stylePicker(_ app: XCUIApplication, current: String) -> XCUIElement {
        let byId = element(app, "automixStylePicker")
        if byId.exists { return byId }
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Style' OR value == %@ OR label == %@", current, current)).firstMatch
    }

    // Keeps the page's element tree with the test result, and prints it, so a failure shows what was on screen.
    private func attachTree(_ app: XCUIApplication, named name: String) {
        let tree = app.debugDescription
        print("DEBUGTREE " + name + " " + tree)
        let attachment = XCTAttachment(string: tree)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // Waits until the element stops moving (a scroll or an animation is over).
    private func waitUntilSteady(_ element: XCUIElement) {
        var last = CGRect.null
        var steady = 0
        let end = Date().addingTimeInterval(10)
        while steady < 2 && Date() < end {
            let frame = element.exists ? element.frame : CGRect.zero
            if frame == last { steady += 1 } else { steady = 0 }
            last = frame
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    // Scrolls so the Style row sits in the middle part of the screen, clear of the navigation bar and the bottom.
    // Each drag moves by what is really missing and ends with a hold, so the list does not fling on.
    private func centreThePicker(_ app: XCUIApplication, current: String) {
        let height = app.frame.height
        for _ in 0..<12 {
            let picker = stylePicker(app, current: current)
            if picker.exists && picker.isHittable {
                let mid = picker.frame.midY
                if mid > height * 0.3 && mid < height * 0.7 && picker.frame.minY > 150 { return }
                // Move the content by (target - mid), at most half a screen per drag.
                let delta = max(-height * 0.5, min(height * 0.5, height * 0.45 - mid))
                let startY = max(0.2, min(0.8, 0.5 - delta / height / 2))
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY + delta / height))
                from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
                waitUntilSteady(picker)
            } else {
                // The row is not built yet (or is off screen): scroll a little and look again.
                nudge(app, up: false)
            }
        }
    }

    // Opens the Style menu and taps `title`. The menu is waited for, not slept for; if it does not show,
    // the page is re-centred and it is opened again (up to three times).
    private func choose(_ app: XCUIApplication, from current: String, to title: String) {
        let option = app.buttons[title].firstMatch
        var opened = false
        for attempt in 1...3 {
            centreThePicker(app, current: current)
            let picker = stylePicker(app, current: current)
            XCTAssertTrue(picker.exists && picker.isHittable, "the Style row is not on screen")
            picker.tap()
            if option.waitForExistence(timeout: 8) { opened = true; break }
            print("STYLEMENU attempt \(attempt): the menu did not show")
            attachTree(app, named: "style-menu-missing-\(attempt)")
            // If a menu is open but its items are named differently, a second tap on the row closes it.
            if picker.exists && picker.isHittable && !option.exists { Thread.sleep(forTimeInterval: 1) }
        }
        XCTAssertTrue(opened, "the Style menu never showed \(title)")
        option.tap()
        // Wait until the row shows the new style (its label reads "Style, <name>").
        let picker = stylePicker(app, current: title)
        let shown = NSPredicate(format: "label CONTAINS %@", title)
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: shown, object: picker)], timeout: 10)
        if result != .completed { attachTree(app, named: "style-not-changed") }
        XCTAssertEqual(result, .completed, "the Style row did not change to \(title)")
        waitUntilSteady(picker)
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
