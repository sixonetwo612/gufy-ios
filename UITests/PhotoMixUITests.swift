import XCTest

// "Soundtrack this" from Made for you: the drawn demo photo gives songs, its two halves read differently,
// and Play starts them.
final class PhotoMixUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 240
    }

    func testDemoPhotoMakesAMix() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-FakePhoto", "-look.skin", "pocket"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()
        XCTAssertTrue(element(app, "skin.home.pocket").waitForExistence(timeout: 60))
        let made = app.buttons.matching(identifier: "skinMadeForYou").firstMatch
        XCTAssertTrue(made.waitForExistence(timeout: 15))
        if !made.isHittable { app.swipeUp() }   // Pocket's row can sit below the fold
        made.tap()

        let door = element(app, "photoMixDoor")
        XCTAssertTrue(door.waitForExistence(timeout: 20))
        XCTAssertGreaterThanOrEqual(door.frame.height, 43.5)
        door.tap()
        let demo = element(app, "photoMixDemo")
        XCTAssertTrue(demo.waitForExistence(timeout: 20))
        settle()
        attachScreenshot(named: "photomix-start")
        demo.tap()

        let line = element(app, "photoMixLine")
        XCTAssertTrue(line.waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "photoMixSong0").waitForExistence(timeout: 20))
        settle()
        attachScreenshot(named: "photomix-whole")

        let photo = element(app, "photoMixPhoto")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        XCTAssertTrue(element(app, "photoMixWhole").waitForExistence(timeout: 20))
        settle()
        attachScreenshot(named: "photomix-dark")
        let darkLine = line.label
        let darkSong = element(app, "photoMixSong0").label

        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        settle()
        attachScreenshot(named: "photomix-bright")
        XCTAssertTrue(line.label != darkLine || element(app, "photoMixSong0").label != darkSong,
                      "the bright side reads like the dark side: \(darkLine)")

        // Vision's scene is for the whole photo, never for one spot.
        XCTAssertFalse(line.label.contains(", for "), line.label)

        element(app, "photoMixPlay").tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
        settle()
        attachScreenshot(named: "photomix-playing")
    }

    // The classic Home has no sparkles button: its shelf's "See all" is the way in.
    func testClassicHomeReachesTheDoor() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-FakePhoto", "-look.skin", "classic"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        let all = element(app, "madeForYouAll")
        XCTAssertTrue(all.waitForExistence(timeout: 60))
        for _ in 0..<4 where !all.isHittable { app.swipeUp() }
        settle()
        attachScreenshot(named: "photomix-classic-home")
        all.tap()
        let door = element(app, "photoMixDoor")
        XCTAssertTrue(door.waitForExistence(timeout: 20))
        settle()
        attachScreenshot(named: "photomix-classic-door")
    }
}
