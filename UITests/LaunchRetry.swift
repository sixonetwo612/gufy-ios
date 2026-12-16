import XCTest

// The first app launch after the unit tests in a CI shard sometimes hangs and fails with "Application ... does not
// have a process ID" (runs 49682380363, 49728644114: the first UI test failed after ~90 s and only passed on the
// xcodebuild retry). XCUIApplication.launch() cannot be caught, so a failed launch is swallowed here
// (non-strict expected failure), the app is stopped, and the launch is tried once more.
extension XCUIApplication {
    func launchRetrying() {
        XCTExpectFailure("a cold simulator launch can fail once", options: {
            let options = XCTExpectedFailure.Options()
            options.isStrict = false
            options.issueMatcher = { issue in
                let text = issue.compactDescription.lowercased()
                return text.contains("process id") || text.contains("failed to launch")
            }
            return options
        }()) {
            launch()
        }
        if state == .runningForeground || state == .runningBackground { return }
        terminate()
        sleep(5)
        launch()
    }
}
