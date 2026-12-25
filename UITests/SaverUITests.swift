import XCTest

// The Saver look: pure black, no glass or blur, nothing moving. The app is launched with -FxProbe, which
// shows how many blurs and moving things are on screen as the label of element "fxProbe" ("blur=N motion=M").
// With Saver on, Now Playing must read blur=0 motion=0 (for Classic and every built look). One control test
// without Saver proves the probe really counts effects. Uses the made-up library (-FakePlex) and art (-FakeArt).
final class SaverUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    override func tearDown() {
        // The toggle test saves Saver for real: put the look back so later test files start on Classic.
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-ResetLook"]
        app.launch()
        sleep(2)
        app.terminate()
    }

    // -ResetLook clears any saved look first; the extra arguments (-look.saver YES, -look.skin ...) are
    // launch arguments, which win over saved settings and are never saved.
    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-ResetLook", "-OpenPage", "album:album-1"] + extra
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

    // A short settle so art is on screen and the effects have settled.
    private func settle() { Thread.sleep(forTimeInterval: 3) }

    // Plays the full-art album from its page.
    private func playAlbum(_ app: XCUIApplication) {
        let play = element(app, "albumPlay")
        XCTAssertTrue(play.waitForExistence(timeout: 60))
        play.tap()
        settle()
    }

    // Opens Now Playing (it may open by itself after Play). `marker` is an id that only Now Playing shows.
    private func openNowPlaying(_ app: XCUIApplication, marker: String) {
        let now = element(app, marker)
        if !now.waitForExistence(timeout: 5) {
            XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 30))
            app.buttons["miniPlayerOpen"].firstMatch.tap()
        }
        XCTAssertTrue(now.waitForExistence(timeout: 15))
    }

    // The probe's numbers, or nil when it does not exist (waits up to 10 s).
    private func readProbe(_ app: XCUIApplication) -> (blur: Int, motion: Int)? {
        let probe = element(app, "fxProbe")
        guard probe.waitForExistence(timeout: 10) else { return nil }
        let label = probe.label
        var blur: Int?
        var motion: Int?
        for part in label.split(separator: " ") {
            let pair = part.split(separator: "=")
            guard pair.count == 2, let number = Int(pair[1]) else { continue }
            if pair[0] == "blur" { blur = number }
            if pair[0] == "motion" { motion = number }
        }
        guard let blur = blur, let motion = motion else { return nil }
        return (blur, motion)
    }

    // Saver on, one look: play, open Now Playing, settle, nothing blurred and nothing moving.
    private func checkStill(skin: String?, shot: String) {
        var extra = ["-look.saver", "YES", "-FxProbe"]
        if let skin = skin { extra += ["-look.skin", skin] }
        let app = launch(extra)
        playAlbum(app)
        openNowPlaying(app, marker: skin.map { "skin.nowplaying.\($0)" } ?? "nowPlayingBackground")
        settle()
        attachScreenshot(named: shot)

        guard let probe = readProbe(app) else {
            XCTFail("the fxProbe label was not found")
            return
        }
        XCTAssertEqual(probe.blur, 0, "blurred things on screen with Saver on")
        XCTAssertEqual(probe.motion, 0, "moving things on screen with Saver on")
    }

    func testSaverNowPlayingIsStill() { checkStill(skin: nil, shot: "saver-nowplaying") }
    func testSaverSandwichIsStill() { checkStill(skin: "sandwich", shot: "saver-sandwich-nowplaying") }
    func testSaverChainIsStill() { checkStill(skin: "chain", shot: "saver-chain-nowplaying") }
    func testSaverCaseIsStill() { checkStill(skin: "case", shot: "saver-case-nowplaying") }
    func testSaverWheelIsStill() { checkStill(skin: "wheel", shot: "saver-wheel-nowplaying") }
    func testSaverTitleCardIsStill() { checkStill(skin: "titlecard", shot: "saver-titlecard-nowplaying") }
    func testSaverLineupIsStill() { checkStill(skin: "lineup", shot: "saver-lineup-nowplaying") }
    func testSaverHaloIsStill() { checkStill(skin: "halo", shot: "saver-halo-nowplaying") }
    func testSaverContactIsStill() { checkStill(skin: "contact", shot: "saver-contact-nowplaying") }
    func testSaverPocketIsStill() { checkStill(skin: "pocket", shot: "saver-pocket-nowplaying") }
    func testSaverStencilIsStill() { checkStill(skin: "stencil", shot: "saver-stencil-nowplaying") }
    func testSaverTimeIsStill() { checkStill(skin: "time", shot: "saver-time-nowplaying") }
    func testSaverRosterIsStill() { checkStill(skin: "roster", shot: "saver-roster-nowplaying") }
    func testSaverXrayIsStill() { checkStill(skin: "xray", shot: "saver-xray-nowplaying") }

    // The control: without Saver the probe sees the blurred cover on Now Playing, so a 0 above means something.
    func testWithoutSaverProbeSeesEffects() {
        let app = launch(["-FxProbe"])
        playAlbum(app)
        openNowPlaying(app, marker: "nowPlayingBackground")
        settle()
        guard let probe = readProbe(app) else {
            XCTFail("the fxProbe label was not found")
            return
        }
        XCTAssertGreaterThan(probe.blur, 0, "the probe saw no blur without Saver, so it proves nothing")
    }

    // Settings > Looks has the Saver switch, and it turns on.
    func testSaverToggle() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeArt", "-ResetLook"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        let settings = element(app, "settingsButton")
        XCTAssertTrue(settings.waitForExistence(timeout: 60))
        settings.tap()
        jumpToSetting(app, search: "looks", resultId: "looks.open")
        let link = element(app, "looksLink")
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()

        // The switch sits below the Look grid: scroll down to it.
        XCTAssertTrue(element(app, "skin.classic").waitForExistence(timeout: 15))
        let toggle = app.switches["saverToggle"]
        for _ in 0..<5 where !(toggle.exists && toggle.isHittable) { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "the Saver switch never showed")
        XCTAssertEqual(toggle.value as? String, "0")
        // A tap on the row's middle lands on the label; tap the switch knob at the trailing edge.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        sleep(1)
        XCTAssertEqual(app.switches["saverToggle"].value as? String, "1")
    }
}
