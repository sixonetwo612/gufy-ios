import XCTest

// The 13 looks over busy, photo-like made-up art (-FakeArt -FakeRichArt): screenshots of the album page,
// Now Playing and Home, to judge by eye whether text and controls stay readable.
final class SkinsRichArtUITests: XCTestCase, SkinSteps {
    override func setUp() { continueAfterFailure = true }

    private func shoot(_ skin: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-FakeRichArt", "-look.skin", skin, "-OpenPage", "album:album-1"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries (TODO.md CI notes)
        app.launch()

        openAlbumAndPlay(app, skin: skin)
        attachScreenshot(named: "rich-\(skin)-album")

        openNowPlaying(app, skin: skin)
        settle()
        attachScreenshot(named: "rich-\(skin)-nowplaying")

        closeNowPlaying(app, skin: skin)
        // A skin's album page may hide the app's tab bar: go back first, then tap Home.
        let back = element(app, "skinBackButton")
        if !app.tabBars.buttons["Home"].isHittable && back.waitForExistence(timeout: 3) && back.isHittable {
            back.tap()
        }
        tapTab(app, "Home")
        XCTAssertTrue(element(app, "skin.home.\(skin)").waitForExistence(timeout: 15))
        settle()
        attachScreenshot(named: "rich-\(skin)-home")
    }

    func testSandwich() { shoot("sandwich") }
    func testChain() { shoot("chain") }
    func testCase() { shoot("case") }
    func testWheel() { shoot("wheel") }
    func testTitleCard() { shoot("titlecard") }
    func testLineup() { shoot("lineup") }
    func testHalo() { shoot("halo") }
    func testContact() { shoot("contact") }
    func testPocket() { shoot("pocket") }
    func testStencil() { shoot("stencil") }
    func testTime() { shoot("time") }
    func testRoster() { shoot("roster") }
    func testXray() { shoot("xray") }
}
