import XCTest

// The 13 looks at the biggest ordinary iOS text size: screenshots to judge by eye, and every step must still work.
final class SkinsLargeTextUITests: XCTestCase, SkinSteps {
    override func setUp() { continueAfterFailure = true }

    private func shoot(_ skin: String) {
        shootLook(skin, prefix: "xxxl", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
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

// The same at the third accessibility text size (Settings > Accessibility > Larger Text).
final class SkinsHugeTextUITests: XCTestCase, SkinSteps {
    override func setUp() { continueAfterFailure = true }

    private func shoot(_ skin: String) {
        shootLook(skin, prefix: "ax3", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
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
