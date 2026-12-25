import XCTest

// Speed measurements on a made-up 5000-album library (Sources/App/SpeedProbe.swift does the measuring).
// Each result is printed as "SPEED <scenario> <json>" and checked against a budget. The budgets are about
// twice the Debug numbers of 2026-12-25 (DESIGN.md "Speed measurements"), because the full CI run is a
// Debug build on a shared Mac: they catch a big step back, not a small one. While the app measures, the
// test only waits: a UI query would run on the app's main thread and spoil the numbers.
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

    // The middle run has to stay under the budget; a missing number fails too.
    private func budget(_ numbers: [String: Any], _ key: String, under limit: Double, _ scenario: String) {
        guard let value = numbers[key] as? Double else {
            XCTFail("\(scenario): no \(key)")
            return
        }
        XCTAssertLessThan(value, limit, "\(scenario): \(key) is over its budget")
    }

    private func medians(_ json: [String: Any]) -> [String: Any] {
        return json["median"] as? [String: Any] ?? [:]
    }

    // cpu: main-thread CPU in ms for the whole scroll.
    private func checkScroll(_ scenario: String, cpu: Double) {
        let json = checked(scenario)
        XCTAssertGreaterThan(median(json, "movedPt"), 0, scenario)
        budget(medians(json), "mainCpuMs", under: cpu, scenario)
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
        budget(middle, "longestWallMs", under: 11_000, "launch")
    }

    func testScrollAlbums() { checkScroll("scroll-albums", cpu: 9_500) }
    func testScrollArtists() { checkScroll("scroll-artists", cpu: 20_000) }
    func testScrollHome() { checkScroll("scroll-home", cpu: 8_500) }

    // Before the speed fixes the longest freeze here was 2109 ms in Debug.
    func testRefresh() {
        budget(medians(checked("refresh")), "longestWallMs", under: 600, "refresh")
    }

    func testSearch() {
        budget(medians(checked("search")), "mainCpuMs", under: 1_500, "search")
    }

    // A look's Home may scroll very little or not at all, so the distance is not checked.
    private func look(_ skin: String, cpu: Double) {
        let json = checked("scroll-look-\(skin)", extra: ["-look.skin", skin])
        XCTAssertEqual(json["skin"] as? String, skin)
        budget(medians(json), "mainCpuMs", under: cpu, "scroll-look-\(skin)")
    }

    func testScrollLookSandwich() { look("sandwich", cpu: 10_000) }
    func testScrollLookChain() { look("chain", cpu: 10_500) }
    func testScrollLookCase() { look("case", cpu: 15_000) }
    func testScrollLookWheel() { look("wheel", cpu: 600) }
    func testScrollLookTitleCard() { look("titlecard", cpu: 7_500) }
    func testScrollLookContactSheet() { look("contact", cpu: 15_000) }
    func testScrollLookLineup() { look("lineup", cpu: 13_500) }
    func testScrollLookTime() { look("time", cpu: 10_000) }
    func testScrollLookRoster() { look("roster", cpu: 600) }
    func testScrollLookXray() { look("xray", cpu: 3_000) }
    func testScrollLookPocket() { look("pocket", cpu: 600) }
    func testScrollLookStencil() { look("stencil", cpu: 12_000) }
    func testScrollLookHalo() { look("halo", cpu: 6_000) }
}
