import XCTest
@testable import GufyPlayer

// The rules for moving covers inside the app: when they may play, when they may download, and
// which covers get one of the six slots.
final class MotionCoverRulesTests: XCTestCase {
    private let wifi = NetworkState(isOnline: true, isExpensive: false, isConstrained: false, onWiFi: true)
    private let mobile = NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: false)
    private let lowData = NetworkState(isOnline: true, isExpensive: false, isConstrained: true, onWiFi: true)
    private let hotspot = NetworkState(isOnline: true, isExpensive: true, isConstrained: false, onWiFi: true)
    private let offline = NetworkState(isOnline: false, isExpensive: false, isConstrained: false, onWiFi: false)

    // MARK: may play

    func testPlaysWhenNothingIsWrong() {
        let c = MotionConditions()
        XCTAssertTrue(MotionRules.mayPlay(c))
        XCTAssertNil(MotionRules.pauseReason(c))
    }

    func testBackgroundStops() {
        var c = MotionConditions()
        c.appIsActive = false
        XCTAssertFalse(MotionRules.mayPlay(c))
        XCTAssertEqual(MotionRules.pauseReason(c), "background")
    }

    func testLowPowerStops() {
        var c = MotionConditions()
        c.lowPowerMode = true
        XCTAssertFalse(MotionRules.mayPlay(c))
        XCTAssertEqual(MotionRules.pauseReason(c), "lowPower")
    }

    // Reduce Motion is NOT a reason to pause: the user's own "Moving covers" switch is the control.
    // The rules do not even know about it, so covers play with it on.
    func testReduceMotionDoesNotPause() {
        let c = MotionConditions()
        XCTAssertTrue(MotionRules.mayPlay(c))
        XCTAssertNotEqual(MotionRules.pauseReason(c), "reduceMotion")
    }

    func testThermalSeriousAndCriticalStopButFairDoesNot() {
        var c = MotionConditions()
        c.thermalState = .fair
        XCTAssertTrue(MotionRules.mayPlay(c))
        c.thermalState = .serious
        XCTAssertFalse(MotionRules.mayPlay(c))
        XCTAssertEqual(MotionRules.pauseReason(c), "thermal")
        c.thermalState = .critical
        XCTAssertFalse(MotionRules.mayPlay(c))
    }

    func testSettingOffStops() {
        var c = MotionConditions()
        c.settingOn = false
        XCTAssertFalse(MotionRules.mayPlay(c))
        XCTAssertEqual(MotionRules.pauseReason(c), "setting")
    }

    func testPlayingResumesWhenTheConditionEnds() {
        var c = MotionConditions()
        c.lowPowerMode = true
        XCTAssertFalse(MotionRules.mayPlay(c))
        c.lowPowerMode = false
        XCTAssertTrue(MotionRules.mayPlay(c))
    }

    func testTheSettingIsTheFirstReason() {
        var c = MotionConditions()
        c.settingOn = false
        c.appIsActive = false
        c.lowPowerMode = true
        XCTAssertEqual(MotionRules.pauseReason(c), "setting")
    }

    // MARK: may fetch

    func testFetchOnlyOnPlainWiFi() {
        let c = MotionConditions()
        XCTAssertTrue(MotionRules.mayFetch(c, network: wifi))
        XCTAssertFalse(MotionRules.mayFetch(c, network: mobile))
        XCTAssertFalse(MotionRules.mayFetch(c, network: lowData))
        XCTAssertFalse(MotionRules.mayFetch(c, network: hotspot))
        XCTAssertFalse(MotionRules.mayFetch(c, network: offline))
    }

    func testNoFetchWhilePlayingIsNotAllowed() {
        var c = MotionConditions()
        c.lowPowerMode = true
        XCTAssertFalse(MotionRules.mayFetch(c, network: wifi))
        c = MotionConditions()
        c.settingOn = false
        XCTAssertFalse(MotionRules.mayFetch(c, network: wifi))
        c = MotionConditions()
        c.appIsActive = false
        XCTAssertFalse(MotionRules.mayFetch(c, network: wifi))
    }

    // A video that is already on disk plays on any network: the play rule never looks at the network.
    func testACachedVideoNeedsNoWiFi() {
        let c = MotionConditions()
        XCTAssertTrue(MotionRules.mayPlay(c))
        XCTAssertFalse(MotionRules.mayFetch(c, network: mobile))
    }

    // MARK: the slots

    func testAtMostSixPlay() {
        let shown = Array(1...10)    // oldest first
        let winners = MotionRules.winners(shownOrder: shown)
        XCTAssertEqual(winners.count, 6)
    }

    func testTheMostRecentlyShownWin() {
        let winners = MotionRules.winners(shownOrder: Array(1...10))
        XCTAssertEqual(winners, Set(5...10))
    }

    func testFewerThanSixAllPlay() {
        XCTAssertEqual(MotionRules.winners(shownOrder: [3, 1, 2]), Set([1, 2, 3]))
        XCTAssertEqual(MotionRules.winners(shownOrder: [Int]()), Set<Int>())
    }

    func testExactlySixAllPlay() {
        XCTAssertEqual(MotionRules.winners(shownOrder: Array(1...6)), Set(1...6))
    }

    func testAFreedSlotGoesToTheNewestWaiting() {
        // Cover 4 left the screen: the five that remain plus 3 (the newest that lost before) play.
        let before = MotionRules.winners(shownOrder: [1, 2, 3, 4, 5, 6, 7, 8, 9], limit: 6)
        XCTAssertEqual(before, Set(4...9))
        let after = MotionRules.winners(shownOrder: [1, 2, 3, 5, 6, 7, 8, 9], limit: 6)
        XCTAssertEqual(after, Set([3, 5, 6, 7, 8, 9]))
    }

    func testLimitOfZeroPlaysNothing() {
        XCTAssertEqual(MotionRules.winners(shownOrder: [1, 2], limit: 0), Set<Int>())
    }

    func testTheConstants() {
        XCTAssertEqual(MotionRules.maxPlaying, 6)
        XCTAssertEqual(MotionRules.maxLookups, 2)
        XCTAssertEqual(MotionRules.lookupDelaySeconds, 1.0)
    }

    // MARK: the album a cover belongs to

    func testAlbumFromATrackUsesTheAlbumKey() {
        let track = Track(key: "t", title: "Song", artist: "Band", album: "Record", albumKey: "42")
        let album = MotionAlbum(track: track)
        XCTAssertEqual(album.key, "42")
        XCTAssertEqual(album.artist, "Band")
        XCTAssertEqual(album.name, "Record")
    }

    func testAlbumFromATrackWithoutKeyUsesArtistAndName() {
        let track = Track(key: "t", title: "Song", artist: "Band", album: "Record", albumKey: "")
        XCTAssertEqual(MotionAlbum(track: track).key, "Band|Record")
    }

    func testAlbumFromATrackFallsBackToTheTrackArtist() {
        let track = Track(key: "t", title: "Song", artist: "", trackArtist: "Solo", album: "Record", albumKey: "7")
        XCTAssertEqual(MotionAlbum(track: track).artist, "Solo")
    }

    // MARK: the lookup gate (at most two at once)

    @MainActor
    func testGateLetsTwoInAndTheThirdWaits() async {
        let gate = LookupGate(limit: 2)
        let first = await gate.enter()
        let second = await gate.enter()
        XCTAssertTrue(first)
        XCTAssertTrue(second)
        XCTAssertEqual(gate.active, 2)

        let third = Task { @MainActor in await gate.enter() }
        // Let the third reach the waiting line.
        for _ in 0..<50 where gate.waiting == 0 { await Task.yield() }
        XCTAssertEqual(gate.waiting, 1)

        gate.leave()                       // the place goes straight to the third
        let thirdResult = await third.value
        XCTAssertTrue(thirdResult)
        XCTAssertEqual(gate.active, 2)
        gate.leave()
        gate.leave()
        XCTAssertEqual(gate.active, 0)
    }

    @MainActor
    func testACancelledWaiterIsLetGo() async {
        let gate = LookupGate(limit: 1)
        _ = await gate.enter()
        let waiter = Task { @MainActor in await gate.enter() }
        for _ in 0..<50 where gate.waiting == 0 { await Task.yield() }
        XCTAssertEqual(gate.waiting, 1)
        waiter.cancel()
        let result = await waiter.value
        XCTAssertFalse(result)
        XCTAssertEqual(gate.waiting, 0)
        XCTAssertEqual(gate.active, 1)
        gate.leave()
        XCTAssertEqual(gate.active, 0)
    }

    // MARK: restarting a stopped cover

    private func resumeState(wants: Bool = true, onScreen: Bool = true, active: Bool = true,
                             paused: Bool = true, item: Bool = true) -> MotionResume.State {
        return MotionResume.State(wantsToPlay: wants, onScreen: onScreen, appActive: active,
                                  paused: paused, hasItem: item)
    }

    func testPausedVisibleCoverPlaysAgain() {
        XCTAssertEqual(MotionResume.action(resumeState()), .play)
    }

    func testPlayingCoverIsLeftAlone() {
        XCTAssertEqual(MotionResume.action(resumeState(paused: false)), .none)
    }

    func testHiddenOrBackgroundOrReleasedCoverStaysStopped() {
        XCTAssertEqual(MotionResume.action(resumeState(onScreen: false)), .none)
        XCTAssertEqual(MotionResume.action(resumeState(active: false)), .none)
        XCTAssertEqual(MotionResume.action(resumeState(wants: false)), .none)
    }

    func testCoverWithNoVideoLeftIsRebuilt() {
        XCTAssertEqual(MotionResume.action(resumeState(paused: false, item: false)), .rebuild)
    }

    func testRebuildsAreLimited() {
        XCTAssertTrue(MotionResume.mayRebuild(attempts: 0))
        XCTAssertTrue(MotionResume.mayRebuild(attempts: MotionResume.maxRebuilds - 1))
        XCTAssertFalse(MotionResume.mayRebuild(attempts: MotionResume.maxRebuilds))
    }
}
