import XCTest

// The "Made for you" button on each look's own Home: it is there and can be tapped. On Pocket it also
// opens the page and a mix, and the way back lands on Pocket's Home again.
final class MadeForYouDoorUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    // Starts the app in one look and returns the door once it is on screen.
    private func checkDoor(_ skin: String) -> (XCUIApplication, XCUIElement?) {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-look.skin", skin]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()
        XCTAssertTrue(element(app, "skin.home.\(skin)").waitForExistence(timeout: 60))
        let doors = app.buttons.matching(identifier: "skinMadeForYou")
        XCTAssertTrue(doors.firstMatch.waitForExistence(timeout: 15), skin)
        settle()
        attachScreenshot(named: "door-\(skin)-home")
        // Halo has one per page; Pocket's row can sit below the fold.
        if !doors.allElementsBoundByIndex.contains(where: { $0.isHittable }) { app.swipeUp() }
        let door = doors.allElementsBoundByIndex.first(where: { $0.isHittable })
        XCTAssertNotNil(door, "\(skin): the button is not on screen")
        if let door {
            XCTAssertGreaterThanOrEqual(door.frame.width, 43.5, skin)
            XCTAssertGreaterThanOrEqual(door.frame.height, 43.5, skin)
        }
        return (app, door)
    }

    func testPocketOpensThePageAndSandwichChainCase() {
        let (app, door) = checkDoor("pocket")
        if let door {
            door.tap()
            let card = app.buttons.matching(identifier: "mixCard").firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 20))
            settle()
            attachScreenshot(named: "made-for-you-page")
            card.tap()
            XCTAssertTrue(element(app, "mixTitle").waitForExistence(timeout: 20))
            element(app, "backPill").tap()     // the mix, back to the page
            XCTAssertTrue(card.waitForExistence(timeout: 20))
            element(app, "backPill").tap()     // the page, back to Home
            XCTAssertTrue(element(app, "skin.home.pocket").waitForExistence(timeout: 20))
        }
        for skin in ["sandwich", "chain", "case"] { _ = checkDoor(skin) }
    }

    func testWheelTitleCardLineupHaloStencil() {
        for skin in ["wheel", "titlecard", "lineup", "halo", "stencil"] { _ = checkDoor(skin) }
    }

    func testContactTimeRosterXray() {
        for skin in ["contact", "time", "roster", "xray"] { _ = checkDoor(skin) }
    }
}
