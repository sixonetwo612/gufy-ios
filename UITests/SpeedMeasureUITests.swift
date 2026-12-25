import XCTest

// Speed measurements on a made-up 5000-album library (Sources/App/SpeedProbe.swift does the measuring).
// Each result is printed as "SPEED <scenario> <json>". For now the tests only check that the run made
// sense; time budgets come later. While the app measures, the test only waits: a UI query would run on
// the app's main thread and spoil the numbers.
final class SpeedMeasureUITests: XCTestCase {
    private static var prepared = false

    override func setUp() {
        continueAfterFailure = false
        if !SpeedMeasureUITests.prepared {
            guard speedRun("prepare") != nil else { return }
            SpeedMeasureUITests.prepared = true
        }
    }

    // After the last speed test: put the look back and remove the big files.
    override class func tearDown() {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-ResetLook", "-SpeedRun", "cleanup"]
        let done = XCTDarwinNotificationExpectation(notificationName: "xyz.gufy.speed.done")
        app.launch()
        _ = XCTWaiter.wait(for: [done], timeout: 60)
        app.terminate()
        prepared = false
        super.tearDown()
    }

    // Starts the app on one scenario, waits for it to say it is done and reads the result.
    @discardableResult
    private func speedRun(_ scenario: String, extra: [String] = []) -> [String: Any]? {
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-ResetLook", "-SpeedRun", scenario] + extra
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"  // XCTest logging slowed queries 20-40 s (TODO.md CI notes)
        let done = XCTDarwinNotificationExpectation(notificationName: "xyz.gufy.speed.done")
        app.launch()
        defer { app.terminate() }
        guard XCTWaiter.wait(for: [done], timeout: 150) == .completed else {
            XCTFail("\(scenario): no result within 150 s")
            return nil
        }
        let label = app.descendants(matching: .any).matching(identifier: "speedResult").firstMatch
        guard label.waitForExistence(timeout: 30) else {
            XCTFail("\(scenario): no speedResult element")
            return nil
        }
        let text = label.label
        print("SPEED \(scenario) \(text)")
        guard let json = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
            XCTFail("\(scenario): the result is not JSON")
            return nil
        }
        return json
    }

    // One scenario with the checks every one has to pass.
    @discardableResult
    private func checked(_ scenario: String, extra: [String] = []) -> [String: Any] {
        guard let json = speedRun(scenario, extra: extra) else { return [:] }
        XCTAssertEqual(json["coverMisses"] as? Int, 0, scenario)
        XCTAssertEqual(json["albums"] as? Int, 5000, scenario)
        return json
    }

    private func median(_ json: [String: Any], _ key: String) -> Double {
        return (json["median"] as? [String: Any])?[key] as? Double ?? 0
    }

    private func checkScroll(_ scenario: String) {
        let json = checked(scenario)
        XCTAssertGreaterThan(median(json, "movedPt"), 0, scenario)
    }

    func testLaunch() {
        let launches = (0..<3).map { _ in checked("launch") }
        let medians = launches.compactMap { $0["median"] as? [String: Double] }
        var middle: [String: Double] = [:]
        for key in (medians.first ?? [:]).keys {
            let values = medians.compactMap { $0[key] }.sorted()
            middle[key] = values[values.count / 2]
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["median": middle, "runs": medians],
                                                options: [.sortedKeys])) ?? Data()
        print("SPEED launch-median \(String(decoding: data, as: UTF8.self))")
    }

    func testScrollAlbums() { checkScroll("scroll-albums") }
    func testScrollArtists() { checkScroll("scroll-artists") }
    func testScrollHome() { checkScroll("scroll-home") }
    func testRefresh() { checked("refresh") }
    func testSearch() { checked("search") }

    // A look's Home may scroll very little or not at all, so only the result is recorded.
    private func look(_ skin: String) {
        let json = checked("scroll-look-\(skin)", extra: ["-look.skin", skin])
        XCTAssertEqual(json["skin"] as? String, skin)
    }

    func testScrollLookSandwich() { look("sandwich") }
    func testScrollLookChain() { look("chain") }
    func testScrollLookCase() { look("case") }
    func testScrollLookWheel() { look("wheel") }
    func testScrollLookTitleCard() { look("titlecard") }
    func testScrollLookContactSheet() { look("contact") }
    func testScrollLookLineup() { look("lineup") }
    func testScrollLookTime() { look("time") }
    func testScrollLookRoster() { look("roster") }
    func testScrollLookXray() { look("xray") }
    func testScrollLookPocket() { look("pocket") }
    func testScrollLookStencil() { look("stencil") }
    func testScrollLookHalo() { look("halo") }
}
