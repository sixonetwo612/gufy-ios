import XCTest

// Opens Daily mix, Discover and the older mixes from Home, with a picture of each.
final class DiscoverMixUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testOpenEachMixFromHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeUnplayed"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launch()

        XCTAssertTrue(app.staticTexts["Made for you"].waitForExistence(timeout: 90))
        XCTAssertTrue(element(app, "yourWeekCard").waitForExistence(timeout: 30))     // the fake mix names are in by now
        app.swipeUp(velocity: .slow)
        // Pull back a little so the whole "Made for you" shelf is in view.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        let first = app.buttons.matching(identifier: "mixCard").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        sleep(2)
        attachScreenshot(named: "mixes-home")
        // How far down the row of cards sits, to drag it sideways.
        let row = first.frame.midY

        // (The fake recap renames On repeat and Liked songs.)
        for name in ["Late-night loop", "Daily mix", "Discover", "Pure hearts"] {
            let card = app.buttons.matching(identifier: "mixCard")
                .matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            // Drag the row until the card is well on screen.
            for _ in 0..<6 where !card.exists || card.frame.maxX > app.frame.width || card.frame.minX < 0 {
                let origin = app.coordinate(withNormalizedOffset: .zero)
                let left = !card.exists || card.frame.maxX > app.frame.width
                let from = origin.withOffset(CGVector(dx: app.frame.width * (left ? 0.8 : 0.2), dy: row))
                let to = origin.withOffset(CGVector(dx: app.frame.width * (left ? 0.35 : 0.65), dy: row))
                from.press(forDuration: 0.05, thenDragTo: to)
                sleep(1)
            }
            XCTAssertTrue(card.waitForExistence(timeout: 10), name)
            card.tap()
            XCTAssertTrue(element(app, "mixTitle").waitForExistence(timeout: 20), name)
            XCTAssertEqual(element(app, "mixTitle").label, name)
            XCTAssertTrue(app.buttons["mixPlay"].firstMatch.exists)
            XCTAssertTrue(app.buttons["mixShuffle"].firstMatch.exists)
            sleep(1)
            attachScreenshot(named: "mix-\(name)")
            element(app, "backPill").tap()
            XCTAssertTrue(app.staticTexts["Made for you"].waitForExistence(timeout: 20), name)
        }
    }
}
