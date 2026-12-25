import XCTest

// The Case look's two extras: the booklet on the album page and the neighbour ribbons on Now Playing.
// Uses the made-up library (-FakePlex) and made-up art (-FakeArt); album-1 has the full art.
final class SkinCaseExtrasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-look.skin", "case", "-OpenPage", "album:album-1"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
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

    // Opens Now Playing (it may open by itself after Play) and waits for the look's screen.
    private func openNowPlaying(_ app: XCUIApplication) {
        let now = element(app, "skin.nowplaying.case")
        if !now.waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(now.waitForExistence(timeout: 15))
    }

    func testBooklet() {
        let app = launch()
        XCTAssertTrue(element(app, "skin.album.case").waitForExistence(timeout: 60))
        let row = element(app, "caseBooklet")
        XCTAssertTrue(row.waitForExistence(timeout: 20))

        // the art arrives late, so the line grows: wait until it names all three parts
        let full = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
                               "4 covers", "the era story", "credits")
        let done = XCTNSPredicateExpectation(predicate: full, object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 60), .completed, "booklet row label: \(row.label)")
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(named: "skin-case-booklet-row")

        row.tap()
        XCTAssertTrue(element(app, "caseBookletSheet").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "caseBookletCover.0").waitForExistence(timeout: 10))
        let story = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Rough ideas for the second album.")).firstMatch
        var tries = 0
        while !story.exists && tries < 4 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(story.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(named: "skin-case-booklet")

        let close = element(app, "caseBookletClose")
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        let gone = NSPredicate(format: "exists == false")
        let goneExpectation = XCTNSPredicateExpectation(predicate: gone, object: element(app, "caseBookletSheet"))
        XCTAssertEqual(XCTWaiter().wait(for: [goneExpectation], timeout: 10), .completed, "the booklet sheet should close")
    }

    func testRibbons() {
        let app = launch()
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "skin.album.case").waitForExistence(timeout: 15))
        play.tap()
        Thread.sleep(forTimeInterval: 3)
        openNowPlaying(app)

        // playing album-1: album-5 is the farther neighbour (above), album-3 the nearest
        let far = element(app, "caseNeighbour.album-5")
        let near = element(app, "caseNeighbour.album-3")
        XCTAssertTrue(far.waitForExistence(timeout: 15))
        XCTAssertTrue(near.waitForExistence(timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "caseNeighbour.")).count, 2)
        XCTAssertLessThan(far.frame.minY, near.frame.minY)
        // the buttons keep their own ids (the swap hold once overwrote them) and the ribbons hang right below
        let close = element(app, "skinClose")
        XCTAssertTrue(close.exists)
        XCTAssertLessThan(far.frame.minY - close.frame.maxY, 24)
        Thread.sleep(forTimeInterval: 2)
        attachScreenshot(named: "skin-case-ribbons")

        near.tap()
        let nowGone = NSPredicate(format: "exists == false")
        let goneExpectation = XCTNSPredicateExpectation(predicate: nowGone, object: element(app, "skin.nowplaying.case"))
        XCTAssertEqual(XCTWaiter().wait(for: [goneExpectation], timeout: 15), .completed, "Now Playing should close")
        XCTAssertTrue(element(app, "skin.album.case").waitForExistence(timeout: 15))
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Northbound")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15))
    }
}
