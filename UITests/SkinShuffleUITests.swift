import XCTest

// Looks as themes: the counter ("2 of 13") and the "Shuffle looks" switch on the quick-swap screen,
// and that shuffle gives a different look when another album starts.
// Never pass -look.skin or -look.skinShuffle here: a launch argument overrides the saved value.
final class SkinShuffleUITests: XCTestCase {
    // Every built look's raw value (LookSkin), so the shuffle can land on any of them.
    private let looks = ["sandwich", "chain", "case", "wheel", "titlecard", "contact", "lineup",
                         "time", "roster", "xray", "pocket", "stencil", "halo"]

    override func setUp() {
        continueAfterFailure = true
    }

    // Always put the look (and shuffle) back to Classic so later test files start clean.
    override func tearDown() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-ResetLook"]
        app.launch()
        sleep(2)
        app.terminate()
    }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-ResetLook"] + extra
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

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let inBar = app.tabBars.buttons[name]
        if inBar.waitForExistence(timeout: 5) { inBar.tap() } else { app.buttons[name].firstMatch.tap() }
    }

    // Opens album-1 (Classic), plays it, opens Now Playing and holds the background until the swap screen shows.
    private func openSwapScreen(_ app: XCUIApplication) {
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        play.tap()
        sleep(3)
        // The tap can be lost while the page is still busy (made-up art arriving moves it). If
        // neither Now Playing nor the mini-player came, tap once more.
        if !element(app, "nowPlayingBackground").waitForExistence(timeout: 5)
            && !element(app, "miniPlayer").waitForExistence(timeout: 10) {
            XCTContext.runActivity(named: "Play had no effect, tapping it once more") { _ in play.tap() }
            sleep(3)
        }
        if !element(app, "nowPlayingBackground").waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(element(app, "nowPlayingBackground").waitForExistence(timeout: 15))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.45)).press(forDuration: 1.0)
        XCTAssertTrue(element(app, "lookSwap").waitForExistence(timeout: 15))
        sleep(2)
    }

    // Waits until the element's value (or label) satisfies the predicate.
    private func wait(_ el: XCUIElement, _ format: String, timeout: TimeInterval = 10) -> Bool {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: el)
        return XCTWaiter().wait(for: [exp], timeout: timeout) == .completed
    }

    // Flips a switch: the centre first, then the trailing edge if the value did not change.
    private func flip(_ sw: XCUIElement, to value: String) {
        sw.tap()
        if !wait(sw, "value == '\(value)'", timeout: 3) {
            sw.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
    }

    private func visibleLook(_ app: XCUIApplication) -> String? {
        for look in looks where element(app, "skin.nowplaying.\(look)").exists { return look }
        return nil
    }

    private func closeNowPlaying(_ app: XCUIApplication, skin: String) {
        let now = element(app, "skin.nowplaying.\(skin)")
        for id in ["nowPlayingClose", "skinClose", "skinCloseButton"] {
            let close = element(app, id)
            if close.waitForExistence(timeout: 3) && close.isHittable {
                close.tap()
                break
            }
        }
        if now.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.2))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.95)))
        }
        sleep(1)
    }

    func testSwapCounterAndShuffle() {
        let app = launch(["-OpenPage", "album:album-1"])
        openSwapScreen(app)

        // Classic has no number.
        XCTAssertFalse(element(app, "swapCounter").exists)

        element(app, "swap.chain").tap()
        let counter = element(app, "swapCounter")
        XCTAssertTrue(counter.waitForExistence(timeout: 10))
        XCTAssertTrue(wait(counter, "label == '2 of 13'"), "counter shows 2 of 13 on Chain")

        // Both switches are real, tappable and side by side.
        let follow = element(app, "swapFollowEra")
        let shuffle = element(app, "swapShuffle")
        XCTAssertTrue(shuffle.waitForExistence(timeout: 10))
        XCTAssertEqual(shuffle.value as? String, "0")
        XCTAssertTrue(follow.isHittable)
        XCTAssertTrue(shuffle.isHittable)
        XCTAssertFalse(follow.frame.intersects(shuffle.frame), "the two switches must not overlap")
        // The words "Shuffle looks" sit between the two switches; without them the gap is only about 35 pt.
        XCTAssertGreaterThan(shuffle.frame.minX - follow.frame.maxX, 90, "the Shuffle looks label is squeezed out")

        // Shuffle on: the look changes at once and the pager follows, so the counter moves.
        flip(shuffle, to: "1")
        XCTAssertEqual(shuffle.value as? String, "1")
        XCTAssertTrue(wait(counter, "label != '2 of 13'"), "the pager follows the new look")
        sleep(1)
        attachScreenshot(named: "skin-swap-shuffle")

        let done = element(app, "swapDone")
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        sleep(1)
    }

    func testShuffleGivesANewLookPerAlbum() {
        let app = launch(["-OpenPage", "album:album-1"])
        openSwapScreen(app)

        let shuffle = element(app, "swapShuffle")
        XCTAssertTrue(shuffle.waitForExistence(timeout: 10))
        flip(shuffle, to: "1")
        XCTAssertEqual(shuffle.value as? String, "1")
        let done = element(app, "swapDone")
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        sleep(2)

        // Which look is showing now?
        var first: String?
        for _ in 0..<10 where first == nil {
            first = visibleLook(app)
            if first == nil { sleep(1) }
        }
        let firstLook = try? XCTUnwrap(first, "a look is on screen after Done")
        guard let firstLook else { return }
        closeNowPlaying(app, skin: firstLook)

        // The album page is now drawn by the look and has no tab bar: go back first.
        let named = element(app, "skinBackButton")
        let back = named.waitForExistence(timeout: 3) ? named : element(app, "skinBack")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the album page has a back button")
        back.tap()

        // Start another album from the Albums tab.
        tapTab(app, "Albums")
        let cells = app.descendants(matching: .any).matching(identifier: "albumCell")
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 30))
        cells.firstMatch.tap()   // A to Z: "Café Nocturne" comes first, "Glass Coast" (album-1) second
        let play = element(app, "albumPlay")
        if play.waitForExistence(timeout: 30) {
            play.tap()
        } else {
            let row = app.buttons.matching(identifier: "trackRow").firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30))
            row.tap()
        }
        sleep(3)

        // Open Now Playing (it may open by itself) and check the look is a different one.
        if visibleLook(app) == nil {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
            sleep(2)
        }
        let secondLook = visibleLook(app)
        XCTAssertNotNil(secondLook)
        XCTAssertNotEqual(secondLook, firstLook, "another album should start with a different look")
    }
}
