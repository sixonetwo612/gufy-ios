import XCTest
@testable import GufyPlayer

// The lock screen fixes: the motion cover shape check, the "Gufy player on lock screen" setting
// and the "only the newest update" helper used for the Live Activity.
final class LockScreenFixTests: XCTestCase {
    // MARK: motion cover shape

    func testAspectCheckAcceptsTheRightShapes() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("needs iOS 26") }
        XCTAssertTrue(LockScreenMotion.aspectFits(width: 1080, height: 1440, kind: .tall))
        XCTAssertTrue(LockScreenMotion.aspectFits(width: 1000, height: 1000, kind: .square))
        // 0.7397 is within 0.06 of 0.75
        XCTAssertTrue(LockScreenMotion.aspectFits(width: 1080, height: 1460, kind: .tall))
    }

    func testAspectCheckRejectsTheWrongShapes() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("needs iOS 26") }
        XCTAssertFalse(LockScreenMotion.aspectFits(width: 1440, height: 1080, kind: .tall))
        XCTAssertFalse(LockScreenMotion.aspectFits(width: 1000, height: 1000, kind: .tall))
        XCTAssertFalse(LockScreenMotion.aspectFits(width: 1080, height: 1440, kind: .square))
        XCTAssertFalse(LockScreenMotion.aspectFits(width: 0, height: 1440, kind: .tall))
    }

    // MARK: Live Activity setting

    func testLiveActivityClosesOnPauseByDefault() {
        let key = WidgetSync.liveActivityClosesOnPauseKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved = saved { UserDefaults.standard.set(saved, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertTrue(WidgetSync.liveActivityClosesOnPause)
        UserDefaults.standard.set(false, forKey: key)
        XCTAssertFalse(WidgetSync.liveActivityClosesOnPause)
    }

    func testLiveActivityIsOffByDefaultAndFollowsTheSetting() {
        let key = WidgetSync.liveActivityKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved = saved { UserDefaults.standard.set(saved, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertFalse(WidgetSync.liveActivityEnabled)
        UserDefaults.standard.set(true, forKey: key)
        XCTAssertTrue(WidgetSync.liveActivityEnabled)
        UserDefaults.standard.set(false, forKey: key)
        XCTAssertFalse(WidgetSync.liveActivityEnabled)
    }

    // MARK: newest-update-only helper

    func testFirstWishStartsTheWorkerAndLaterOnesAreMerged() {
        var c = LatestValueCoalescer<Int>()
        XCTAssertTrue(c.submit(1))            // starts the worker
        XCTAssertEqual(c.takeNext(), 1)       // worker takes it, now busy applying
        XCTAssertFalse(c.submit(2))           // worker already running
        XCTAssertFalse(c.submit(3))
        XCTAssertFalse(c.submit(4))
        XCTAssertEqual(c.takeNext(), 4)       // only the newest is left
        XCTAssertNil(c.takeNext())            // nothing more: worker stops
        XCTAssertFalse(c.isBusy)
        XCTAssertTrue(c.submit(5))            // a new wish starts a new worker
    }
}
