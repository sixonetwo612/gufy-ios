import XCTest
@testable import GufyPlayer

// Pins "Shuffle looks" (Sources/Core/LookShuffle.swift and the shuffle part of LookStore).
final class LookShuffleTests: XCTestCase {

    private func freshDefaults() -> UserDefaults {
        let name = "LookShuffleTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testPool() {
        XCTAssertEqual(LookShuffle.pool, [.sandwich, .chain, .jewelCase, .wheel, .titleCard, .contactSheet, .lineup,
                                          .time, .roster, .xray, .pocket, .stencil, .halo])
    }

    func testNextPicksFromTheOthers() {
        // After Chain the 12 others: sandwich, case, wheel, titleCard, contactSheet, lineup, time, roster, xray,
        // pocket, stencil, halo.
        XCTAssertEqual(LookShuffle.next(after: .chain, roll: 0), .sandwich)
        XCTAssertEqual(LookShuffle.next(after: .chain, roll: 0.12), .jewelCase)
        XCTAssertEqual(LookShuffle.next(after: .chain, roll: 0.34), .contactSheet)
        XCTAssertEqual(LookShuffle.next(after: .chain, roll: 0.6), .roster)
        XCTAssertEqual(LookShuffle.next(after: .chain, roll: 0.99), .halo)
        XCTAssertEqual(LookShuffle.next(after: .chain, roll: 1), .halo)
        XCTAssertEqual(LookShuffle.next(after: .chain, roll: -1), .sandwich)
        // After Classic all 13.
        XCTAssertEqual(LookShuffle.next(after: .classic, roll: 0), .sandwich)
        XCTAssertEqual(LookShuffle.next(after: .classic, roll: 0.5), .lineup)
        XCTAssertEqual(LookShuffle.next(after: .classic, roll: 0.75), .xray)
        XCTAssertEqual(LookShuffle.next(after: .classic, roll: 0.99), .halo)
    }

    func testNeverTheSameTwiceNorClassic() {
        for current in LookShuffle.pool + [.classic] {
            for roll in stride(from: 0.0, to: 1.0, by: 0.05) {
                let result = LookShuffle.next(after: current, roll: roll)
                XCTAssertNotEqual(result, current)
                XCTAssertNotEqual(result, .classic)
                XCTAssertTrue(result.isBuilt)
            }
        }
    }

    func testShouldRoll() {
        func roll(_ on: Bool, _ last: String?, _ now: String?, _ follow: Bool, _ paired: Bool) -> Bool {
            LookShuffle.shouldRoll(on: on, last: last, now: now, followEra: follow, eraHasLook: paired)
        }
        XCTAssertTrue(roll(true, "a", "b", false, false))
        XCTAssertFalse(roll(true, "a", "a", false, false))
        XCTAssertFalse(roll(true, nil, "b", false, false))
        XCTAssertFalse(roll(true, "a", nil, false, false))
        XCTAssertFalse(roll(false, "a", "b", false, false))
        XCTAssertFalse(roll(true, "a", "b", true, true))
        XCTAssertTrue(roll(true, "a", "b", true, false))
        XCTAssertTrue(roll(true, "a", "b", false, true))
    }

    // MARK: LookStore

    func testStoreShuffleIsOffByDefaultAndSaved() {
        let defaults = freshDefaults()
        let store = LookStore(defaults: defaults)
        XCTAssertFalse(store.skinShuffle)
        store.setSkinShuffle(true)
        XCTAssertTrue(store.skinShuffle)
        XCTAssertTrue(defaults.bool(forKey: "look.skinShuffle"))
        XCTAssertNotEqual(store.skin, .classic)
        let again = LookStore(defaults: defaults)
        XCTAssertTrue(again.skinShuffle)
        XCTAssertEqual(again.skin, store.skin)
    }

    func testSwitchingOnTwiceRollsOnce() {
        let store = LookStore(defaults: freshDefaults())
        store.setSkinShuffle(true)
        store.setSkin(.chain)
        store.setSkinShuffle(true)
        XCTAssertEqual(store.skin, .chain)
    }

    func testSwitchingOffKeepsTheLook() {
        let store = LookStore(defaults: freshDefaults())
        store.setSkinShuffle(true)
        let look = store.skin
        store.setSkinShuffle(false)
        XCTAssertEqual(store.skin, look)
        XCTAssertFalse(store.skinShuffle)
    }

    func testRollSkin() {
        let store = LookStore(defaults: freshDefaults())
        store.setSkin(.chain)
        store.rollSkin(roll: 0)
        XCTAssertEqual(store.skin, .sandwich)
    }

    func testBackupCarriesShuffle() {
        XCTAssertTrue(SettingsBackup.isCarried("look.skinShuffle"))
    }
}
