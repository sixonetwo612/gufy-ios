import XCTest

// Not a real test. CI runs it once, alone, before the shards' real UI tests (its result is ignored), so the cold
// first launch through the UI-test runner ("Application does not have a process ID") is used up here and not
// by a real test (run 49682380363: testMixIntoThisNowShowsMixPill was the first UI test of its shard).
final class SimWarmUp: XCTestCase {
    func testWarmUp() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-FakePlex", "-FakeAutoMix"]
        app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        app.launch()
        _ = app.staticTexts["Recently added"].waitForExistence(timeout: 90)
        app.terminate()
    }
}
