import XCTest

// Batch 9a (B4): the fan count and "Fans also like" on an artist page, and the fire badge on a song row,
// in the demo (-FakePlex: made-up answers, no network).
final class ArtistExtrasUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func launch(_ page: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", page] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        app.launchRetrying()
        return app
    }

    // Scrolls the page up until the element can be touched.
    private func scrollTo(_ app: XCUIApplication, _ item: XCUIElement) {
        var tries = 0
        while !(item.exists && item.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
    }

    func testArtistPageShowsFansLineAndShelf() {
        let app = launch("artist:Aurora Vale")
        XCTAssertTrue(element(app, "artistSummary").waitForExistence(timeout: 60))
        let line = element(app, "artistFansLine")
        XCTAssertTrue(line.waitForExistence(timeout: 20))
        XCTAssertEqual(line.label, "1.2M fans · Mainstream")
        let shelf = element(app, "alsoLikeShelf")
        XCTAssertTrue(shelf.waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "alsoLikeCard.Mika Sorensen").exists)
        XCTAssertTrue(element(app, "alsoLikeCard.Neon Parade").exists)
    }

    func testLibraryArtistCardOpensTheirPage() {
        let app = launch("artist:Aurora Vale")
        XCTAssertTrue(element(app, "artistSummary").waitForExistence(timeout: 60))
        let card = element(app, "alsoLikeCard.Mika Sorensen")
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        scrollTo(app, card)
        card.tap()
        let title = app.staticTexts.matching(identifier: "artistName")
            .matching(NSPredicate(format: "label == %@", "Mika Sorensen")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20))
    }

    func testHotSongShowsFireBadge() {
        let app = launch("album:album-0")
        XCTAssertTrue(app.buttons.matching(identifier: "trackRow").firstMatch.waitForExistence(timeout: 60))
        XCTAssertTrue(element(app, "fireBadge").waitForExistence(timeout: 20))
    }

    func testFireBadgeGoneWhenSettingIsOff() {
        let app = launch("album:album-0", extra: ["-b9.fireBadge", "NO"])
        XCTAssertTrue(app.buttons.matching(identifier: "trackRow").firstMatch.waitForExistence(timeout: 60))
        // Give the badge the time it would need to show up.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(element(app, "fireBadge").exists)
    }
}
