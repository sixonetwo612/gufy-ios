import XCTest

// The 13 looks over busy, photo-like made-up art (-FakeArt -FakeRichArt): screenshots of the album page,
// Now Playing and Home, to judge by eye whether text and controls stay readable.
final class SkinsRichArtUITests: XCTestCase, SkinSteps {
    override func setUp() { continueAfterFailure = true }

    private func shoot(_ skin: String) {
        shootLook(skin, prefix: "rich", extra: ["-FakeRichArt"])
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
