import XCTest

// The AR album shelf button on each look's own Home: it is there, big enough to tap, and opens the shelf
// (no-AR form in the demo).
final class SkinShelfUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    private func check(_ skin: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-look.skin", skin]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()
        XCTAssertTrue(element(app, "skin.home.\(skin)").waitForExistence(timeout: 60))
        let buttons = app.buttons.matching(identifier: "skinShelf")
        XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "shelf-\(skin)-home")
        // Halo has one per page; Pocket's row can sit below the fold.
        if !buttons.allElementsBoundByIndex.contains(where: { $0.isHittable }) { app.swipeUp() }
        guard let button = buttons.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
            return XCTFail("the shelf button is not on screen")
        }
        XCTAssertGreaterThanOrEqual(button.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(button.frame.height, 43.5)
        button.tap()
        XCTAssertTrue(element(app, "arShelfView").waitForExistence(timeout: 20))
        element(app, "arShelfClose").tap()
        XCTAssertTrue(element(app, "skin.home.\(skin)").waitForExistence(timeout: 20))
    }

    func testSandwich() { check("sandwich") }
    func testChain() { check("chain") }
    func testCase() { check("case") }
    func testWheel() { check("wheel") }
    func testTitleCard() { check("titlecard") }
    func testLineup() { check("lineup") }
    func testHalo() { check("halo") }
    func testStencil() { check("stencil") }
    func testContact() { check("contact") }
    func testPocket() { check("pocket") }
    func testTime() { check("time") }
    func testRoster() { check("roster") }
    func testXray() { check("xray") }
}
