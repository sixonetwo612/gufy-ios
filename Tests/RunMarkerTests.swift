import XCTest
@testable import GufyPlayer

// The "previous run did not exit cleanly" marker.
final class RunMarkerTests: XCTestCase {
    private func makeLog() -> Log {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("marker-\(UUID().uuidString).log")
        return Log(fileURL: file)
    }

    private func makeDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "marker-tests")!
        defaults.removePersistentDomain(forName: "marker-tests")
        return defaults
    }

    func testCleanRunLeavesNoMarker() {
        let defaults = makeDefaults()
        let log = makeLog()
        XCTAssertFalse(RunMarker.appLaunched(defaults: defaults, log: log))
        RunMarker.appWentToBackground(playing: false, defaults: defaults)
        XCTAssertFalse(RunMarker.appLaunched(defaults: defaults, log: log))
        XCTAssertFalse(log.readAll().contains("did not exit cleanly"))
    }

    func testRunThatNeverWentToBackgroundIsReported() {
        let defaults = makeDefaults()
        let log = makeLog()
        RunMarker.appLaunched(defaults: defaults, log: log)
        XCTAssertTrue(RunMarker.appLaunched(defaults: defaults, log: log))
        XCTAssertTrue(log.readAll().contains("did not exit cleanly"))
    }

    func testPlayingInTheBackgroundKeepsTheFlag() {
        let defaults = makeDefaults()
        let log = makeLog()
        RunMarker.appLaunched(defaults: defaults, log: log)
        RunMarker.appWentToBackground(playing: true, defaults: defaults)
        XCTAssertTrue(RunMarker.appLaunched(defaults: defaults, log: log))
    }
}
