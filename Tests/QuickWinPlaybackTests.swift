import XCTest
@testable import GufyPlayer

// Phase 12 batch 1: queue add/remove, stop after, soft fade, headphones and shake rules.
final class QuickWinPlaybackTests: XCTestCase {
    private let songs = Array(FakeLibrary.big(count: 8).tracks)
    private func keys(_ items: [QueueItem]) -> [String] { items.map { $0.track.key } }

    // MARK: queue add and remove

    func testInsertNextGoesRightAfterCurrentInOrder() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<4]), from: 1, shuffle: false)
        let ids = queue.insertNext([songs[6], songs[7]])
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(keys(queue.upcoming), [songs[6].key, songs[7].key, songs[2].key, songs[3].key])
        XCTAssertEqual(queue.current?.track.key, songs[1].key)
        XCTAssertEqual(queue.upcoming.prefix(2).map { $0.id }, ids)
    }

    func testAppendGoesToTheEnd() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<3]), from: 0, shuffle: false)
        queue.append([songs[5], songs[6]])
        XCTAssertEqual(keys(queue.upcoming), [songs[1].key, songs[2].key, songs[5].key, songs[6].key])
    }

    func testNewIdsAreUniqueEvenForTheSameSong() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<3]), from: 0, shuffle: false)
        let a = queue.insertNext([songs[0]])
        let b = queue.append([songs[0]])
        let all = queue.items.map { $0.id }
        XCTAssertEqual(Set(all).count, all.count)
        XCTAssertFalse(a.isEmpty || b.isEmpty)
    }

    func testInsertNextWhileShuffledIsNextInPlayOrder() {
        var queue = PlayQueue.start(tracks: songs, from: 2, shuffle: true)
        let ids = queue.insertNext([songs[0]])
        XCTAssertEqual(queue.upcoming.first?.id, ids.first)
        // Turning shuffle off keeps the added song.
        queue.setShuffle(false)
        XCTAssertTrue(queue.items.contains { $0.id == ids[0] })
        XCTAssertEqual(queue.items.count, songs.count + 1)
    }

    func testAppendWhileShuffledSurvivesUnshuffle() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<4]), from: 0, shuffle: true)
        let ids = queue.append([songs[7]])
        XCTAssertEqual(queue.items.last?.id, ids.first)
        queue.setShuffle(false)
        XCTAssertTrue(queue.items.contains { $0.id == ids[0] })
    }

    func testInsertIntoEmptyQueueStartsIt() {
        var queue = PlayQueue()
        queue.insertNext([songs[3], songs[4]])
        XCTAssertEqual(queue.current?.track.key, songs[3].key)
        XCTAssertEqual(keys(queue.upcoming), [songs[4].key])
    }

    func testRemoveByIdsNeverRemovesCurrent() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<5]), from: 2, shuffle: false)
        let currentID = queue.current!.id
        let upID = queue.upcoming[0].id
        let removed = queue.remove(ids: [currentID, upID])
        XCTAssertEqual(removed, 1)
        XCTAssertEqual(queue.current?.id, currentID)
        XCTAssertEqual(keys(queue.upcoming), [songs[4].key])
    }

    func testRemovingHistoryKeepsTheCurrentSong() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<5]), from: 3, shuffle: false)
        let first = queue.items[0].id
        queue.remove(ids: [first])
        XCTAssertEqual(queue.current?.track.key, songs[3].key)
        XCTAssertEqual(queue.index, 2)
    }

    func testUndoOfAddRestoresTheQueue() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<4]), from: 1, shuffle: false)
        let before = keys(queue.items)
        let ids = queue.insertNext([songs[6]]) + queue.append([songs[7]])
        queue.remove(ids: ids)
        XCTAssertEqual(keys(queue.items), before)
        XCTAssertEqual(queue.current?.track.key, songs[1].key)
    }

    func testRemoveUnknownIdsDoesNothing() {
        var queue = PlayQueue.start(tracks: Array(songs[0..<3]), from: 0, shuffle: false)
        XCTAssertEqual(queue.remove(ids: [999]), 0)
        XCTAssertEqual(queue.items.count, 3)
    }

    // MARK: stop after

    func testStopAfterSongAlwaysStops() {
        XCTAssertTrue(StopAfterRules.shouldStop(mode: .thisSong, currentAlbum: "a", nextAlbum: "a"))
        XCTAssertTrue(StopAfterRules.shouldStop(mode: .thisSong, currentAlbum: "a", nextAlbum: nil))
    }

    func testStopAfterAlbumWaitsForAnotherAlbum() {
        XCTAssertFalse(StopAfterRules.shouldStop(mode: .thisAlbum, currentAlbum: "a", nextAlbum: "a"))
        XCTAssertTrue(StopAfterRules.shouldStop(mode: .thisAlbum, currentAlbum: "a", nextAlbum: "b"))
        XCTAssertTrue(StopAfterRules.shouldStop(mode: .thisAlbum, currentAlbum: "a", nextAlbum: nil))
    }

    func testNoStopAfterNeverStops() {
        XCTAssertFalse(StopAfterRules.shouldStop(mode: nil, currentAlbum: "a", nextAlbum: "b"))
    }

    // MARK: soft fade

    func testStepForThreeTenthsSecond() {
        let step = SoftFade.step(seconds: 0.3, sampleRate: 44100)
        XCTAssertEqual(step, Float(1.0 / 13230.0), accuracy: 1e-9)
        XCTAssertEqual(SoftFade.step(seconds: 0, sampleRate: 44100), 1)
        XCTAssertEqual(SoftFade.step(seconds: 0.3, sampleRate: 0), 1)
    }

    func testGainMovesInAStraightLineAndStops() {
        XCTAssertEqual(SoftFade.gain(start: 1, target: 0, step: 0.25, after: 0), 1)
        XCTAssertEqual(SoftFade.gain(start: 1, target: 0, step: 0.25, after: 2), 0.5, accuracy: 1e-6)
        XCTAssertEqual(SoftFade.gain(start: 1, target: 0, step: 0.25, after: 10), 0)
        XCTAssertEqual(SoftFade.gain(start: 0, target: 1, step: 0.25, after: 1), 0.25, accuracy: 1e-6)
        XCTAssertEqual(SoftFade.gain(start: 0, target: 1, step: 0.25, after: 10), 1)
        XCTAssertEqual(SoftFade.gain(start: 0.5, target: 0.5, step: 0.25, after: 3), 0.5)
    }

    func testApplyFadesSamplesDown() {
        var samples: [Float] = [1, 1, 1, 1, 1]
        samples.withUnsafeMutableBufferPointer {
            SoftFade.apply(samples: $0.baseAddress!, count: 5, start: 1, target: 0, step: 0.25)
        }
        XCTAssertEqual(samples[0], 1, accuracy: 1e-6)
        XCTAssertEqual(samples[1], 0.75, accuracy: 1e-6)
        XCTAssertEqual(samples[2], 0.5, accuracy: 1e-6)
        XCTAssertEqual(samples[3], 0.25, accuracy: 1e-6)
        XCTAssertEqual(samples[4], 0, accuracy: 1e-6)
    }

    func testApplyContinuesSmoothlyAcrossBuffers() {
        // Two buffers in a row give the same result as one long buffer.
        var whole: [Float] = Array(repeating: 1, count: 8)
        whole.withUnsafeMutableBufferPointer {
            SoftFade.apply(samples: $0.baseAddress!, count: 8, start: 0, target: 1, step: 0.1)
        }
        var first: [Float] = Array(repeating: 1, count: 4)
        var second: [Float] = Array(repeating: 1, count: 4)
        first.withUnsafeMutableBufferPointer {
            SoftFade.apply(samples: $0.baseAddress!, count: 4, start: 0, target: 1, step: 0.1)
        }
        let carried = SoftFade.gain(start: 0, target: 1, step: 0.1, after: 4)
        second.withUnsafeMutableBufferPointer {
            SoftFade.apply(samples: $0.baseAddress!, count: 4, start: carried, target: 1, step: 0.1)
        }
        let joined = first + second
        for i in 0..<8 { XCTAssertEqual(joined[i], whole[i], accuracy: 1e-5) }
    }

    func testSavedSecondsIsKeptInRange() {
        XCTAssertEqual(SoftFade.seconds(saved: nil, fallback: 0.3), 0.3)
        XCTAssertEqual(SoftFade.seconds(saved: 0, fallback: 0.3), 0)
        XCTAssertEqual(SoftFade.seconds(saved: -4, fallback: 0.3), 0)
        XCTAssertEqual(SoftFade.seconds(saved: 50, fallback: 0.3), 2)
        XCTAssertEqual(SoftFade.pauseDelay(seconds: 0.3), 0.55, accuracy: 1e-9)
    }

    // MARK: headphones

    func testHeadphonesResumeOnlyAfterARecentPause() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func ok(enabled: Bool = true, ago: TimeInterval?, hasSong: Bool = true, playing: Bool = false) -> Bool {
            HeadphonesRules.shouldResume(enabled: enabled, lastPause: ago.map { now.addingTimeInterval(-$0) },
                                         now: now, hasSong: hasSong, isPlaying: playing)
        }
        XCTAssertTrue(ok(ago: 60))
        XCTAssertTrue(ok(ago: 30 * 60))
        XCTAssertFalse(ok(ago: 30 * 60 + 1))
        XCTAssertFalse(ok(ago: nil))
        XCTAssertFalse(ok(enabled: false, ago: 60))
        XCTAssertFalse(ok(ago: 60, hasSong: false))
        XCTAssertFalse(ok(ago: 60, playing: true))
        XCTAssertFalse(ok(ago: -5))
    }

    // MARK: shake

    func testShakeNeedsEnabledActiveAndCooldown() {
        let now = Date(timeIntervalSince1970: 5_000)
        XCTAssertTrue(ShakeRules.shouldShuffle(enabled: true, appActive: true, lastShake: nil, now: now))
        XCTAssertFalse(ShakeRules.shouldShuffle(enabled: false, appActive: true, lastShake: nil, now: now))
        XCTAssertFalse(ShakeRules.shouldShuffle(enabled: true, appActive: false, lastShake: nil, now: now))
        XCTAssertFalse(ShakeRules.shouldShuffle(enabled: true, appActive: true,
                                                lastShake: now.addingTimeInterval(-2.9), now: now))
        XCTAssertTrue(ShakeRules.shouldShuffle(enabled: true, appActive: true,
                                               lastShake: now.addingTimeInterval(-3.1), now: now))
    }
}
