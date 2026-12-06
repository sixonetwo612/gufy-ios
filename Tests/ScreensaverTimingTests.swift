import XCTest
@testable import GufyPlayer

// The screensaver's timing helpers, the demo launch arguments and its settings search entries.
final class ScreensaverTimingTests: XCTestCase {
    func testAfterSeconds() {
        XCTAssertEqual(ScreensaverTiming.afterSeconds(minutes: 2, demoOverride: nil), 120)
        XCTAssertEqual(ScreensaverTiming.afterSeconds(minutes: 7, demoOverride: nil), 120)   // not a choice -> default 2
        XCTAssertEqual(ScreensaverTiming.afterSeconds(minutes: 10, demoOverride: nil), 600)
        XCTAssertEqual(ScreensaverTiming.afterSeconds(minutes: 10, demoOverride: 3), 3)
    }

    func testSecondsUntilDue() {
        XCTAssertEqual(ScreensaverTiming.secondsUntilDue(afterSeconds: 120, idleSeconds: 20), 100)
        XCTAssertEqual(ScreensaverTiming.secondsUntilDue(afterSeconds: 120, idleSeconds: 120), 0)
        XCTAssertEqual(ScreensaverTiming.secondsUntilDue(afterSeconds: 120, idleSeconds: 500), 0)
    }

    func testShouldShowFollowsContractWithoutOverride() {
        XCTAssertFalse(ScreensaverTiming.shouldShow(on: true, onlyCharging: true, charging: true, playing: true,
                                                    idleSeconds: 119, afterMinutes: 2, demoOverride: nil))
        XCTAssertTrue(ScreensaverTiming.shouldShow(on: true, onlyCharging: true, charging: true, playing: true,
                                                   idleSeconds: 120, afterMinutes: 2, demoOverride: nil))
    }

    func testShouldShowWithDemoOverride() {
        XCTAssertFalse(ScreensaverTiming.shouldShow(on: true, onlyCharging: true, charging: true, playing: true,
                                                    idleSeconds: 2, afterMinutes: 2, demoOverride: 3))
        XCTAssertTrue(ScreensaverTiming.shouldShow(on: true, onlyCharging: true, charging: true, playing: true,
                                                   idleSeconds: 3, afterMinutes: 2, demoOverride: 3))
        // Still needs charging and playing.
        XCTAssertFalse(ScreensaverTiming.shouldShow(on: true, onlyCharging: true, charging: false, playing: true,
                                                    idleSeconds: 30, afterMinutes: 2, demoOverride: 3))
        XCTAssertFalse(ScreensaverTiming.shouldShow(on: true, onlyCharging: false, charging: false, playing: false,
                                                    idleSeconds: 30, afterMinutes: 2, demoOverride: 3))
    }

    func testDemoArguments() {
        let demo = ["-FakePlex", "-ScreensaverAfterSeconds", "3", "-PretendCharging"]
        XCTAssertEqual(ScreensaverTiming.demoAfterSeconds(arguments: demo), 3)
        XCTAssertTrue(ScreensaverTiming.demoPretendsCharging(arguments: demo))
        // Only in the demo.
        XCTAssertNil(ScreensaverTiming.demoAfterSeconds(arguments: ["-ScreensaverAfterSeconds", "3"]))
        XCTAssertFalse(ScreensaverTiming.demoPretendsCharging(arguments: ["-PretendCharging"]))
        // Bad numbers.
        XCTAssertNil(ScreensaverTiming.demoAfterSeconds(arguments: ["-FakePlex", "-ScreensaverAfterSeconds", "x"]))
        XCTAssertNil(ScreensaverTiming.demoAfterSeconds(arguments: ["-FakePlex", "-ScreensaverAfterSeconds", "0"]))
        XCTAssertNil(ScreensaverTiming.demoAfterSeconds(arguments: ["-FakePlex", "-ScreensaverAfterSeconds"]))
    }

    func testSettingsSearchFindsScreensaverAndTV() {
        XCTAssertTrue(SettingsIndex.search("screensaver").contains(where: { $0.id == "screensaver.on" }))
        XCTAssertTrue(SettingsIndex.search("charging").contains(where: { $0.id == "screensaver.charging" }))
        XCTAssertTrue(SettingsIndex.search("start after").contains(where: { $0.id == "screensaver.after" }))
        XCTAssertTrue(SettingsIndex.search("airplay").contains(where: { $0.id == "tv.visualizer" && $0.section == "Screensaver" }))
    }
}
