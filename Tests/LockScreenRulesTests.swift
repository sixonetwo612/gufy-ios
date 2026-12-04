import XCTest
@testable import GufyPlayer

// The rules behind the lock screen staying put: the saved session, the AirPod "interruption",
// giving audio back in the background, the queue info and the exit report line.
final class LockScreenRulesTests: XCTestCase {
    private let songs = Array(FakeLibrary.big(count: 6).tracks)

    // MARK: interruption reasons

    func testPulledOutAirPodIsNotACall() {
        XCTAssertFalse(InterruptionRules.isRealInterruption(reasonRaw: 4))
        XCTAssertTrue(InterruptionRules.isRealInterruption(reasonRaw: 0))
        XCTAssertTrue(InterruptionRules.isRealInterruption(reasonRaw: 1))
        XCTAssertTrue(InterruptionRules.isRealInterruption(reasonRaw: nil))
    }

    // MARK: giving audio back in the background

    func testExtrasAreFreedOnlyWhenPausedAndNotOnScreen() {
        func free(_ playing: Bool = false, _ fading: Bool = false, _ item: Bool = true, _ song: Bool = true,
                  _ active: Bool = false) -> Bool {
            BackgroundRelease.shouldFreeExtras(isPlaying: playing, isFadingOut: fading, hasItem: item,
                                               hasSong: song, appActive: active)
        }
        XCTAssertTrue(free())
        XCTAssertFalse(free(true))
        XCTAssertFalse(free(false, true))
        XCTAssertFalse(free(false, false, false))
        XCTAssertFalse(free(false, false, true, false))
        XCTAssertFalse(free(false, false, true, true, true))
    }

    // MARK: saved session

    func testSnapshotRoundTripKeepsQueueSongShuffleAndRepeat() throws {
        var queue = PlayQueue.start(tracks: songs, from: 2, shuffle: false)
        queue.repeatMode = .all
        let snapshot = try XCTUnwrap(PlaybackSnapshotRules.make(from: queue))
        let data = try JSONEncoder().encode(snapshot)
        let back = try JSONDecoder().decode(PlaybackSnapshot.self, from: data)
        let restored = try XCTUnwrap(PlaybackSnapshotRules.queue(from: back))
        XCTAssertEqual(restored.items.map { $0.track.key }, queue.items.map { $0.track.key })
        XCTAssertEqual(restored.current?.track.key, songs[2].key)
        XCTAssertEqual(restored.repeatMode, .all)
        XCTAssertFalse(restored.isShuffled)
    }

    func testShuffledQueueComesBackShuffledAndCanBeUnshuffled() throws {
        var queue = PlayQueue.start(tracks: songs, from: 1, shuffle: true)
        queue.repeatMode = .one
        let snapshot = try XCTUnwrap(PlaybackSnapshotRules.make(from: queue))
        var restored = try XCTUnwrap(PlaybackSnapshotRules.queue(from: snapshot))
        XCTAssertTrue(restored.isShuffled)
        XCTAssertEqual(restored.repeatMode, .one)
        XCTAssertEqual(restored.current?.track.key, queue.current?.track.key)
        restored.setShuffle(false)
        XCTAssertFalse(restored.isShuffled)
        XCTAssertEqual(restored.current?.track.key, queue.current?.track.key)
    }

    func testEmptyQueueHasNoSnapshotAndBadIndexIsRefused() {
        XCTAssertNil(PlaybackSnapshotRules.make(from: PlayQueue()))
        let bad = PlaybackSnapshot(tracks: songs, index: 99, shuffled: false, repeatMode: "off")
        XCTAssertNil(PlaybackSnapshotRules.queue(from: bad))
    }

    func testLongQueueIsCutAroundTheCurrentSong() throws {
        let many = Array(FakeLibrary.big(count: 1000).tracks)
        let queue = PlayQueue.start(tracks: many, from: 500, shuffle: false)
        let snapshot = try XCTUnwrap(PlaybackSnapshotRules.make(from: queue))
        XCTAssertEqual(snapshot.tracks.count, PlaybackSnapshotRules.maxTracks)
        XCTAssertEqual(snapshot.tracks[snapshot.index].key, many[500].key)
        XCTAssertEqual(snapshot.index, PlaybackSnapshotRules.keepBefore)
        // Near the end the window slides back so it stays full.
        let late = PlayQueue.start(tracks: many, from: 995, shuffle: false)
        let tail = try XCTUnwrap(PlaybackSnapshotRules.make(from: late))
        XCTAssertEqual(tail.tracks.count, PlaybackSnapshotRules.maxTracks)
        XCTAssertEqual(tail.tracks[tail.index].key, many[995].key)
    }

    func testSignatureChangesWithTheQueueButNotWithTime() {
        var queue = PlayQueue.start(tracks: songs, from: 0, shuffle: false)
        let first = PlaybackSnapshotRules.signature(of: queue)
        XCTAssertEqual(first, PlaybackSnapshotRules.signature(of: queue))
        queue.next()
        XCTAssertNotEqual(first, PlaybackSnapshotRules.signature(of: queue))
        let before = PlaybackSnapshotRules.signature(of: queue)
        queue.repeatMode = .all
        XCTAssertNotEqual(before, PlaybackSnapshotRules.signature(of: queue))
    }

    func testResumePosition() {
        XCTAssertEqual(PlaybackSnapshotRules.resumePosition(saved: 42, savedKey: "a", trackKey: "a", durationMs: 200_000), 42)
        // another song: start from the beginning
        XCTAssertEqual(PlaybackSnapshotRules.resumePosition(saved: 42, savedKey: "b", trackKey: "a", durationMs: 200_000), 0)
        XCTAssertEqual(PlaybackSnapshotRules.resumePosition(saved: 42, savedKey: nil, trackKey: "a", durationMs: 200_000), 0)
        // within 3 seconds of the end: start over
        XCTAssertEqual(PlaybackSnapshotRules.resumePosition(saved: 199, savedKey: "a", trackKey: "a", durationMs: 200_000), 0)
        XCTAssertEqual(PlaybackSnapshotRules.resumePosition(saved: 196, savedKey: "a", trackKey: "a", durationMs: 200_000), 196)
        XCTAssertEqual(PlaybackSnapshotRules.resumePosition(saved: -5, savedKey: "a", trackKey: "a", durationMs: nil), 0)
    }

    func testStoreSavesLoadsAndClears() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("session-\(UUID().uuidString).json")
        let defaults = UserDefaults(suiteName: "session-tests")!
        defaults.removePersistentDomain(forName: "session-tests")
        let store = PlaybackSnapshotStore(fileURL: file, defaults: defaults)
        XCTAssertNil(store.load())
        let queue = PlayQueue.start(tracks: songs, from: 3, shuffle: false)
        store.save(try XCTUnwrap(PlaybackSnapshotRules.make(from: queue)))
        store.savePosition(61.5, trackKey: songs[3].key)
        XCTAssertEqual(store.load()?.index, 3)
        XCTAssertEqual(store.loadPosition().seconds, 61.5)
        XCTAssertEqual(store.loadPosition().trackKey, songs[3].key)
        store.clear()
        XCTAssertNil(store.load())
        XCTAssertEqual(store.loadPosition().seconds, 0)
    }

    // MARK: lock screen state

    func testLockScreenStateShowsPlaceCountAndButtons() {
        var queue = PlayQueue.start(tracks: songs, from: 2, shuffle: false)
        var state = LockScreenState.make(queue: queue)
        XCTAssertEqual(state.queueIndex, 2)
        XCTAssertEqual(state.queueCount, 6)
        XCTAssertTrue(state.canGoNext)
        XCTAssertTrue(state.canGoPrevious)
        XCTAssertFalse(state.shuffle)
        queue = PlayQueue.start(tracks: songs, from: 5, shuffle: false)
        state = LockScreenState.make(queue: queue)
        XCTAssertFalse(state.canGoNext)
        queue.repeatMode = .all
        XCTAssertTrue(LockScreenState.make(queue: queue).canGoNext)
        XCTAssertEqual(LockScreenState.make(queue: queue).repeatMode, .all)
        XCTAssertFalse(LockScreenState.make(queue: PlayQueue()).canGoPrevious)
    }

    // MARK: exit report and background marker

    func testExitReportLeavesOutZeros() {
        XCTAssertEqual(ExitReport.line(prefix: "x", counts: [("a", 0), ("b", 2), ("c", 1)]), "x b=2 c=1")
        XCTAssertEqual(ExitReport.line(prefix: "x", counts: [("a", 0)]), "x none")
    }

    func testBackgroundMarkerIsReportedOnlyWhenTheAppNeverCameBack() {
        let defaults = UserDefaults(suiteName: "bg-marker-tests")!
        defaults.removePersistentDomain(forName: "bg-marker-tests")
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertNil(RunMarker.backgroundLine(defaults: defaults, now: start))
        RunMarker.appWentToBackground(playing: false, defaults: defaults, now: start)
        let line = RunMarker.backgroundLine(defaults: defaults, now: start.addingTimeInterval(270))
        XCTAssertEqual(line?.contains("paused"), true)
        XCTAssertEqual(line?.contains("270s"), true)
        RunMarker.appBecameActive(defaults: defaults)
        XCTAssertNil(RunMarker.backgroundLine(defaults: defaults, now: start.addingTimeInterval(300)))
    }
}
