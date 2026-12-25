import XCTest

// Settings > Looks > Looks per era: pair an era with a look, see the pairing saved and "Look follows the era"
// switch on. Saves screenshots era-looks and era-looks-picker. Ids: Sources/Core/EraPairing.swift (EraPairingIDs).
// Made-up library (-FakePlex) and art (-FakeArt): Glass Coast has the full art and the era title "Fake era";
// Paper Moons (newest, no art) is the first row.
final class EraLooksUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    override func tearDown() {
        // Later test files share the simulator: put the look back to Classic with no pairings.
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-ResetLook"]
        app.launch()
        sleep(2)
        app.terminate()
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt"] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        return app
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

    private func value(_ e: XCUIElement) -> String { (e.value as? String) ?? "" }

    // Settings > Looks, then waits for the "Looks per era" link and returns it.
    private func openLooksPage(_ app: XCUIApplication) -> XCUIElement {
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        jumpToSetting(app, search: "looks", resultId: "looks.open")
        let looks = element(app, "looksLink")
        XCTAssertTrue(looks.waitForExistence(timeout: 20))
        looks.tap()
        let link = element(app, "eraLooksLink")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        return link
    }

    func testPairAnEraWithALook() throws {
        var app = launch(["-ResetLook"])
        var link = openLooksPage(app)
        XCTAssertEqual(value(link), "None paired")
        link.tap()

        let glass = element(app, "eraLook.fake era")
        XCTAssertTrue(glass.waitForExistence(timeout: 20))
        XCTAssertEqual(value(glass), "Main look")
        let follow = element(app, "eraLooks.follow")
        XCTAssertTrue(follow.waitForExistence(timeout: 10))
        XCTAssertEqual(value(follow), "0")
        XCTAssertTrue(element(app, "eraLook.paper moons").exists)
        Thread.sleep(forTimeInterval: 3)  // let the era covers load
        attachScreenshot(named: "era-looks")

        // Glass Coast has a pendant, so Chain has its art there.
        glass.tap()
        let chain = element(app, "eraPick.chain")
        XCTAssertTrue(chain.waitForExistence(timeout: 15))
        XCTAssertEqual(value(chain), "Has its art")
        XCTAssertTrue(element(app, "eraPick.main").exists)
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(named: "era-looks-picker")
        chain.tap()

        // The picker closes, the row shows the look, and following switched on by itself.
        XCTAssertTrue(waitForValue(glass, "Chain"))
        XCTAssertEqual(value(element(app, "eraLooks.follow")), "1")
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(named: "era-looks-paired")  // the divider tab in Chain's own font

        // Paper Moons has no art: Chain is offered but marked as missing its art. Main look keeps it unpaired.
        let paper = element(app, "eraLook.paper moons")
        paper.tap()
        let chainThere = element(app, "eraPick.chain")
        XCTAssertTrue(chainThere.waitForExistence(timeout: 15))
        XCTAssertEqual(value(chainThere), "Missing its art")
        element(app, "eraPick.main").tap()
        XCTAssertTrue(waitForValue(paper, "Main look"))

        // Saved: a fresh launch shows the same pairing and the link counts it.
        app.terminate()
        app = launch([])
        link = openLooksPage(app)
        XCTAssertTrue(waitForValue(link, "1 era"))
        link.tap()
        let again = element(app, "eraLook.fake era")
        XCTAssertTrue(again.waitForExistence(timeout: 20))
        XCTAssertEqual(value(again), "Chain")
    }

    private func waitForValue(_ e: XCUIElement, _ expected: String, timeout: TimeInterval = 10) -> Bool {
        let done = expectation(for: NSPredicate(format: "value == %@", expected), evaluatedWith: e)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }
}
