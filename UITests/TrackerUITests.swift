import XCTest

// Batch 9a (B3): the leak-tracker pages, in the demo (-FakePlex), which serves one made-up tracker
// ("Aurora Vale Tracker", sheet id demo-tracker-sheet) without any network.
final class TrackerUITests: XCTestCase {
    private let sheet = "demo-tracker-sheet"

    override func setUp() { continueAfterFailure = false }

    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-OpenPage", page]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // An element with this identifier whose label contains `text`.
    private func element(_ app: XCUIApplication, _ id: String, containing text: String) -> XCUIElement {
        let predicate = NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, text)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    func testTrackerListShowsTheTracker() {
        let app = launch("tracker:list")
        XCTAssertTrue(element(app, "trackerList").waitForExistence(timeout: 30))
        let tile = element(app, "trackerTile.\(sheet)", containing: "Aurora Vale Tracker")
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "trackerUnseenBadge").exists)
    }

    func testEraGridShowsErasCountsAndNewBadge() {
        let app = launch("tracker:eras:\(sheet)")
        XCTAssertTrue(element(app, "trackerEras").waitForExistence(timeout: 30))
        // "4 songs" (plus " · n playable" once the library matcher works).
        XCTAssertTrue(element(app, "eraTile.Orchard Tapes", containing: "4 songs").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "eraTile.Glass Coast Demos", containing: "2 songs").exists)
        XCTAssertTrue(element(app, "eraNewBadge").exists)
        XCTAssertTrue(element(app, "trackerNewsLink").exists)
    }

    func testOpeningAnEraShowsItsSongs() {
        let app = launch("tracker:era:\(sheet):Orchard Tapes")
        XCTAssertTrue(element(app, "trackerEra").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "eraSong", containing: "Golden Hour").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "eraSong", containing: "Afterglow").exists)
        XCTAssertTrue(element(app, "eraSong", containing: "Hidden Garden").exists)
        // Hidden Garden is not in the library, but the sheet has a link for it.
        XCTAssertTrue(element(app, "songOpenLink").exists)
    }

    func testNewsPageListsItsItems() {
        let app = launch("tracker:news:\(sheet)")
        XCTAssertTrue(element(app, "trackerNews").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "trackerNewsItem", containing: "Glass Coast Demos").waitForExistence(timeout: 10))
        // The list is lazy: scroll until the later items exist.
        for title in ["Afterglow", "Golden Hour"] {
            let item = element(app, "trackerNewsItem", containing: title)
            var tries = 0
            while !item.exists && tries < 5 {
                app.swipeUp()
                tries += 1
            }
            let labels = app.descendants(matching: .any).matching(identifier: "trackerNewsItem").allElementsBoundByIndex.map { $0.label }
            XCTAssertTrue(item.waitForExistence(timeout: 5), "missing news item \(title); rows: \(labels)")
        }
    }

    func testArtistPageShowsTheTrackerRow() {
        let app = launch("artist:Aurora Vale")
        XCTAssertTrue(element(app, "artistName").waitForExistence(timeout: 30))
        let row = element(app, "trackerRow")
        var tries = 0
        while !row.exists && tries < 4 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "trackerErasLink").exists)
        XCTAssertTrue(element(app, "trackerNewsLink").exists)
    }

    func testAddATrackerByAPastedLink() throws {
        throw XCTSkip("until B1 merge")
    }

    func testPlayableFilterShowsOnlyErasWithLibrarySongs() throws {
        throw XCTSkip("until B2 merge")
    }
}
