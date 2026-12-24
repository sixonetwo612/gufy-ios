import XCTest

// Shared helper for album mini player still checks
extension SkinSteps {
    func checkAlbumMiniIsStill(_ skin: String, mode: String, flags: [String]) {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-FakeRichArt", "-ResetLook", "-FxProbe", "-look.skin", skin, "-OpenPage", "album:album-1"] + flags
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()

        openAlbumAndPlay(app, skin: skin)
        if element(app, "skin.nowplaying.\(skin)").exists {
            closeNowPlaying(app, skin: skin)
            settle()
        }
        attachScreenshot(named: "\(mode)-\(skin)-album")

        XCTAssertEqual(app.buttons.matching(identifier: "miniPlayerOpen").count, 1, "one mini player on the album page")
        XCTAssertTrue(element(app, "skinAlbumPlayPause").isHittable, "the look's own mini player shows")

        let probe = element(app, "fxProbe")
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        XCTAssertEqual(probe.label, "blur=0 motion=0", "\(skin) album page in \(mode)")
    }
}

final class SaverAlbumMiniUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
    }

    func testSandwich() {
        checkAlbumMiniIsStill("sandwich", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testChain() {
        checkAlbumMiniIsStill("chain", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testCase() {
        checkAlbumMiniIsStill("case", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testWheel() {
        checkAlbumMiniIsStill("wheel", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testTitleCard() {
        checkAlbumMiniIsStill("titlecard", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testLineup() {
        checkAlbumMiniIsStill("lineup", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testHalo() {
        checkAlbumMiniIsStill("halo", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testContact() {
        checkAlbumMiniIsStill("contact", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testPocket() {
        checkAlbumMiniIsStill("pocket", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testStencil() {
        checkAlbumMiniIsStill("stencil", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testTime() {
        checkAlbumMiniIsStill("time", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testRoster() {
        checkAlbumMiniIsStill("roster", mode: "saver", flags: ["-look.saver", "YES"])
    }

    func testXray() {
        checkAlbumMiniIsStill("xray", mode: "saver", flags: ["-look.saver", "YES"])
    }
}

final class LowPowerAlbumMiniUITests: XCTestCase, SkinSteps {
    override func setUp() {
        continueAfterFailure = true
    }

    func testSandwich() {
        checkAlbumMiniIsStill("sandwich", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testChain() {
        checkAlbumMiniIsStill("chain", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testCase() {
        checkAlbumMiniIsStill("case", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testWheel() {
        checkAlbumMiniIsStill("wheel", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testTitleCard() {
        checkAlbumMiniIsStill("titlecard", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testLineup() {
        checkAlbumMiniIsStill("lineup", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testHalo() {
        checkAlbumMiniIsStill("halo", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testContact() {
        checkAlbumMiniIsStill("contact", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testPocket() {
        checkAlbumMiniIsStill("pocket", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testStencil() {
        checkAlbumMiniIsStill("stencil", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testTime() {
        checkAlbumMiniIsStill("time", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testRoster() {
        checkAlbumMiniIsStill("roster", mode: "lowpower", flags: ["-FakeLowPower"])
    }

    func testXray() {
        checkAlbumMiniIsStill("xray", mode: "lowpower", flags: ["-FakeLowPower"])
    }
}
