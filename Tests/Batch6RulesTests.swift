import XCTest
@testable import GufyPlayer

// Pins the pure rules of Batch 6: lyric sync, drops, favourite looks, screensaver.
final class Batch6RulesTests: XCTestCase {
    // MARK: LyricSync
    func testLyricSyncClean() {
        XCTAssertEqual(LyricSync.clean(0.1 + 0.2), 0.3)
        XCTAssertEqual(LyricSync.clean(12), 10)
        XCTAssertEqual(LyricSync.clean(-10.5), -10)
        XCTAssertEqual(LyricSync.clean(0.004), 0)
        XCTAssertEqual(LyricSync.clean(.nan), 0)
        XCTAssertEqual(LyricSync.clean(-0.004).sign, .plus)
    }

    func testLyricSyncNudgeTapAndShownTime() {
        XCTAssertEqual(LyricSync.nudged(0, by: 3), 0.3)
        XCTAssertEqual(LyricSync.nudged(0.3, by: -5), -0.2)
        XCTAssertEqual(LyricSync.nudged(9.95, by: 1), 10)
        XCTAssertEqual(LyricSync.tapped(lineTime: 30, playback: 31.25), 1.25)
        XCTAssertEqual(LyricSync.shownTime(playback: 31.25, offset: 1.25), 30)
        XCTAssertEqual(LyricSync.key(for: "123"), "lyrics.offset.123")
        XCTAssertEqual(LyricSync.playbackTime(lineTime: 30, offset: 1.25), 31.25)
        XCTAssertEqual(LyricSync.playbackTime(lineTime: 30, offset: -2), 28)
        XCTAssertEqual(LyricSync.playbackTime(lineTime: 0.5, offset: -2), 0)
        XCTAssertEqual(LyricSync.shownTime(playback: LyricSync.playbackTime(lineTime: 42, offset: 0.7), offset: 0.7), 42, accuracy: 1e-9)
    }

    func testLyricSyncLabel() {
        XCTAssertEqual(LyricSync.label(0), "In sync")
        XCTAssertEqual(LyricSync.label(0.3), "0.3 s later")
        XCTAssertEqual(LyricSync.label(-1.25), "1.25 s earlier")
        XCTAssertEqual(LyricSync.label(2), "2 s later")
    }

    // MARK: MilkDrops
    private let energy = [Double](repeating: 0.3, count: 8) + [Double](repeating: 0.9, count: 4) + [Double](repeating: 0.5, count: 4)

    func testDropsFromTheMap() {
        let map = SongMap(duration: 64, sections: [0, 16, 32, 48], energy: energy)
        XCTAssertEqual(MilkDrops.times(in: map), [32])
    }

    func testNoDropsWithoutMapParts() {
        XCTAssertEqual(MilkDrops.times(in: SongMap(duration: 64, energy: energy)), [])
        XCTAssertEqual(MilkDrops.times(in: SongMap(duration: 64, sections: [0, 32])), [])
        XCTAssertEqual(MilkDrops.times(in: SongMap(duration: 0, sections: [0, 32], energy: energy)), [])
    }

    func testSmallJumpOrQuietAfterIsNoDrop() {
        let soft = [Double](repeating: 0.5, count: 8) + [Double](repeating: 0.65, count: 8)
        XCTAssertEqual(MilkDrops.times(in: SongMap(duration: 64, sections: [0, 32], energy: soft)), [])
        let quiet = [Double](repeating: 0.1, count: 8) + [Double](repeating: 0.55, count: 8)
        XCTAssertEqual(MilkDrops.times(in: SongMap(duration: 64, sections: [0, 32], energy: quiet)), [])
    }

    func testDropWatchFiresOnceAndNotOnSeeks() {
        var watch = MilkDropWatch(drops: [32])
        XCTAssertFalse(watch.update(time: 31.0))
        XCTAssertFalse(watch.update(time: 31.9))
        XCTAssertTrue(watch.update(time: 32.0))
        XCTAssertFalse(watch.update(time: 32.1))
        watch.reset(drops: [32])
        XCTAssertFalse(watch.update(time: 10))
        XCTAssertFalse(watch.update(time: 40))     // seek over the drop
        XCTAssertFalse(watch.update(time: 20))     // seek back
        XCTAssertFalse(watch.update(time: 31.5))   // seek forward
        XCTAssertTrue(watch.update(time: 32.5))
    }

    // MARK: MilkFavourites
    func testFavourites() {
        let names = ["a", "b", "c", "d"]
        XCTAssertEqual(MilkFavourites.clean(["d", "x", "b", "d"], names: names), ["d", "b"])
        XCTAssertEqual(MilkFavourites.toggled(["d"], name: "b"), ["d", "b"])
        XCTAssertEqual(MilkFavourites.toggled(["d", "b"], name: "d"), ["b"])
        XCTAssertEqual(MilkFavourites.shufflePool(names: names, favourites: ["d", "b"], favouritesOnly: true), [1, 3])
        XCTAssertEqual(MilkFavourites.shufflePool(names: names, favourites: ["b"], favouritesOnly: true), [0, 1, 2, 3])
        XCTAssertEqual(MilkFavourites.shufflePool(names: names, favourites: ["d", "b"], favouritesOnly: false), [0, 1, 2, 3])
    }

    func testShufflePickFromPool() {
        var shuffle = MilkShuffle(seed: 7)
        for _ in 0..<200 {
            let choice = shuffle.pick(from: [1, 3, 5], except: 3)
            XCTAssertTrue(choice == 1 || choice == 5)
        }
        XCTAssertEqual(shuffle.pick(from: [3], except: 3), 3)
        XCTAssertEqual(shuffle.pick(from: [], except: 3), 0)
        XCTAssertTrue([2, 4].contains(shuffle.pick(from: [2, 4], except: 9)))
    }

    // MARK: Screensaver
    func testScreensaverRules() {
        XCTAssertTrue(Screensaver.keepAwake(on: true, onlyCharging: true, charging: true, playing: true))
        XCTAssertFalse(Screensaver.keepAwake(on: true, onlyCharging: true, charging: false, playing: true))
        XCTAssertTrue(Screensaver.keepAwake(on: true, onlyCharging: false, charging: false, playing: true))
        XCTAssertFalse(Screensaver.keepAwake(on: true, onlyCharging: false, charging: true, playing: false))
        XCTAssertFalse(Screensaver.keepAwake(on: false, onlyCharging: false, charging: true, playing: true))
        XCTAssertFalse(Screensaver.shouldShow(on: true, onlyCharging: true, charging: true, playing: true, idleSeconds: 119, afterMinutes: 2))
        XCTAssertTrue(Screensaver.shouldShow(on: true, onlyCharging: true, charging: true, playing: true, idleSeconds: 120, afterMinutes: 2))
        XCTAssertTrue(Screensaver.shouldShow(on: true, onlyCharging: true, charging: true, playing: true, idleSeconds: 120, afterMinutes: 7))
        XCTAssertEqual(Screensaver.cleanAfter(5), 5)
        XCTAssertEqual(Screensaver.cleanAfter(7), 2)
    }
}
