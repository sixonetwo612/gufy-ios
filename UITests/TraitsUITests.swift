import XCTest

// Batch 5 in -FakePlex mode (the songs' traits are made up by SongTraits.fake): Smooth order on the Queue page,
// Build a set from Home, and More like this from Now Playing > More.
final class TraitsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        XCTAssertTrue(app.staticTexts["Recently added"].waitForExistence(timeout: 60))
        return app
    }

    // Open an album page and play it from its Play button.
    private func playAlbum(_ app: XCUIApplication, cellIndex: Int) {
        let inBar = app.tabBars.buttons["Albums"]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons["Albums"].firstMatch.tap() }
        let cell = app.descendants(matching: .any).matching(identifier: "albumCell").element(boundBy: cellIndex)
        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        cell.tap()
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 30))
        play.tap()
    }

    private func openNowPlaying(_ app: XCUIApplication) {
        let open = app.buttons["miniPlayerOpen"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 30))
        open.tap()
    }

    private func openQueue(_ app: XCUIApplication) {
        openNowPlaying(app)
        let queueButton = app.buttons["queueButton"].firstMatch
        XCTAssertTrue(queueButton.waitForExistence(timeout: 30))
        queueButton.tap()
    }

    func testSmoothOrderFromTheQueuePage() {
        let app = launch()
        playAlbum(app, cellIndex: 0)
        openQueue(app)
        XCTAssertTrue(app.buttons["queueRow"].firstMatch.waitForExistence(timeout: 30))
        let menu = element(app, "queueMenu")
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let smooth = element(app, "queueSmooth")
        XCTAssertTrue(smooth.waitForExistence(timeout: 10))
        // The item is enabled once the songs' traits are counted.
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: smooth)
        waitForExpectations(timeout: 15)
        smooth.tap()
        // Either the order changed (an Undo banner) or it was already smooth (a short note).
        let banner = element(app, "undoBanner")
        let note = element(app, "queueNote")
        let answered = NSPredicate(block: { _, _ in banner.exists || note.exists })
        expectation(for: answered, evaluatedWith: nil)
        waitForExpectations(timeout: 30)
        attachScreenshot(named: "50-smooth-order")
    }

    func testBuildASetAndPlayIt() {
        let app = launch()
        // The entry sits on Home under the mixes; scroll to it.
        let entry = element(app, "buildSetEntry")
        var tries = 0
        while !(entry.exists && entry.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        let seedTitle = element(app, "setSeedTitle")
        XCTAssertTrue(seedTitle.waitForExistence(timeout: 30))
        let seed = seedTitle.label
        let thirty = app.buttons["30 min"].firstMatch
        XCTAssertTrue(thirty.waitForExistence(timeout: 10))
        thirty.tap()
        let summary = element(app, "setSummary")
        XCTAssertTrue(summary.waitForExistence(timeout: 30))
        expectation(for: NSPredicate(format: "label CONTAINS 'min'"), evaluatedWith: summary)
        waitForExpectations(timeout: 30)
        attachScreenshot(named: "51-build-a-set")
        let play = element(app, "setPlay")
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play)
        waitForExpectations(timeout: 30)
        play.tap()

        // The set plays: it starts with the starting song, and the queue lists the rest.
        let mini = element(app, "miniPlayerTitle")
        XCTAssertTrue(mini.waitForExistence(timeout: 30))
        expectation(for: NSPredicate(format: "label == %@", seed), evaluatedWith: mini)
        waitForExpectations(timeout: 30)
        openQueue(app)
        XCTAssertTrue(app.buttons["queueRow"].firstMatch.waitForExistence(timeout: 30))
        attachScreenshot(named: "52-set-in-queue")
    }

    func testMoreLikeThisFromNowPlaying() {
        let app = launch()
        playAlbum(app, cellIndex: 0)
        openNowPlaying(app)
        let more = app.buttons["moreButton"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        more.tap()
        let like = element(app, "moreLikeThisButton")
        XCTAssertTrue(like.waitForExistence(timeout: 10))
        like.tap()
        let row = app.buttons["similarRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        attachScreenshot(named: "53-more-like-this")
        let play = element(app, "similarPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        // The page closes and the songs play.
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: play)
        waitForExpectations(timeout: 30)
        // The More sheet underneath is closed too: Now Playing is what shows.
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element(app, "nowPlayingMore"))
        waitForExpectations(timeout: 30)
        XCTAssertTrue(element(app, "nowPlayingTitle").waitForExistence(timeout: 10))
    }
}
