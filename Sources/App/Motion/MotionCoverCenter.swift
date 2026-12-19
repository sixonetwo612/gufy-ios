import Foundation
import SwiftUI
import UIKit
import Observation

// Helpers for the places that are not SwiftUI views (the motion and art video centers, Milk) and so cannot
// read `@Environment(\.stillLook)`. Event driven: no timers.
enum SaverWatch {
    // True in Low Power Mode or with the Saver look on (the same rule as StillRule.isStill).
    static var lowPowerOrSaver: Bool {
        StillRule.isStill(saver: LookStore.shared.saver, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    // Calls `apply` each time the Saver look is switched. `apply` returns false to stop watching.
    @MainActor
    static func watch(_ apply: @escaping @MainActor () -> Bool) {
        withObservationTracking {
            _ = LookStore.shared.saver
        } onChange: {
            // onChange runs just before the new value lands; look after it has.
            Task { @MainActor in
                if apply() { watch(apply) }
            }
        }
    }
}

// Decides which covers on screen may move right now, and finds their videos.
//
// Everything is event driven (no timers, no polling):
// - a cover that appears tells the center; one that leaves tells it again;
// - background, Low Power Mode, heat and the Settings switch each post a
//   notification, and the center re-decides when one arrives;
// - Apple is asked about a cover only after it stayed on screen for one second (one cancellable sleep).
// It never touches the music: no audio session, no Now Playing info.
@MainActor
final class MotionCoverCenter {
    static let shared = MotionCoverCenter()

    // The Settings switch (default on).
    nonisolated static let settingKey = "motion.inApp"
    nonisolated static var settingIsOn: Bool {
        return UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    // With -FakePlex -FakeMotion every album gets the same made-up video (no network).
    nonisolated static let fakeMotion = ProcessInfo.processInfo.arguments.contains("-FakeMotion")

    let service = AppleMotionService.shared      // the lock screen uses the same one (and cache)
    let gate = LookupGate(limit: MotionRules.maxLookups)

    private(set) var conditions: MotionConditions
    private var slots: [ObjectIdentifier: MotionCoverSlot] = [:]
    private var nextOrder = 0
    private var lastPlayingCount = -1
    private var lastReason: String?
    private var fakeTask: Task<URL?, Never>?

    private init() {
        var start = MotionConditions()
        start.appIsActive = UIApplication.shared.applicationState != .background
        start.lowPowerMode = SaverWatch.lowPowerOrSaver
        start.thermalState = ProcessInfo.processInfo.thermalState
        start.settingOn = MotionCoverCenter.settingIsOn
        conditions = start

        let notes = NotificationCenter.default
        notes.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update { $0.appIsActive = false } }
        }
        notes.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update { $0.appIsActive = true } }
        }
        notes.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update { $0.lowPowerMode = SaverWatch.lowPowerOrSaver } }
        }
        notes.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update { $0.thermalState = ProcessInfo.processInfo.thermalState } }
        }
        // The Saver look counts like Low Power Mode: covers stop and show their still picture.
        SaverWatch.watch { [weak self] in
            self?.update { $0.lowPowerMode = SaverWatch.lowPowerOrSaver }
            return self != nil
        }
    }

    // Settings calls this after the switch is turned.
    func settingChanged() {
        update { $0.settingOn = MotionCoverCenter.settingIsOn }
    }

    private func update(_ change: (inout MotionConditions) -> Void) {
        var next = conditions
        change(&next)
        guard next != conditions else { return }
        conditions = next
        decide()
    }

    // MARK: covers coming and going

    func register(_ slot: MotionCoverSlot) {
        slot.order = nextOrder
        nextOrder += 1
        slots[ObjectIdentifier(slot)] = slot
    }

    func unregister(_ slot: MotionCoverSlot) {
        guard slots.removeValue(forKey: ObjectIdentifier(slot)) != nil else { return }
        decide()
    }

    // A cover found (or lost) its video: choose again who plays.
    func slotChanged() {
        decide()
    }

    // The one demo video, made on first use.
    func fakeVideo() async -> URL? {
        if let task = fakeTask { return await task.value }
        let task = Task<URL?, Never> { await FakeMotionVideo.file() }
        fakeTask = task
        return await task.value
    }

    // MARK: the decision

    // Gives the playing slots to the most recently shown covers that have a video, and everyone
    // else the still. Also lets covers that were waiting for permission look for their video.
    private func decide() {
        let reason = MotionRules.pauseReason(conditions)
        var winners = Set<ObjectIdentifier>()
        if reason == nil {
            let ready = slots.values.filter { $0.file != nil }.sorted { $0.order < $1.order }
            winners = MotionRules.winners(shownOrder: ready.map { ObjectIdentifier($0) })
        }
        for (id, slot) in slots {
            slot.setPlaying(winners.contains(id))
        }
        if reason != lastReason {
            lastReason = reason
            if let reason = reason {
                Log.shared.write("cover motion paused reason=\(reason)")
            } else if lastPlayingCount >= 0 {
                Log.shared.write("cover motion resumed")
            }
        }
        if winners.count != lastPlayingCount {
            lastPlayingCount = winners.count
            Log.shared.write("cover motion playing n=\(winners.count)")
        }
        if reason == nil {
            for slot in slots.values { slot.retryLookupIfWaiting() }
        }
    }
}

// One cover on screen. It lives as long as the cover view does; it is "on screen" between
// appear() and disappear().
@MainActor
final class MotionCoverSlot: ObservableObject {
    // The video this cover should show right now, or nil for the still.
    @Published private(set) var playing: URL?

    // The video found for this cover (cached or just downloaded), whether or not it may play.
    private(set) var file: URL?
    var order = 0

    private var album: MotionAlbum?
    private var isFake = false
    private var network: () -> NetworkState = { NetworkState() }
    private var onScreen = false
    private var setupTask: Task<Void, Never>?
    private var lookupTask: Task<Void, Never>?
    private var needsLookup = false      // not cached, and not yet allowed to look it up

    func appear(album: MotionAlbum, isFake: Bool, network: @escaping () -> NetworkState) {
        disappear()
        guard !isFake || MotionCoverCenter.fakeMotion else { return }
        self.album = album
        self.isFake = isFake
        self.network = network
        onScreen = true
        MotionCoverCenter.shared.register(self)
        setupTask = Task { [weak self] in
            await self?.findVideo()
        }
    }

    // The cover left the screen: stop and let go of the player at once.
    func disappear() {
        guard onScreen else { return }
        onScreen = false
        setupTask?.cancel()
        lookupTask?.cancel()
        setupTask = nil
        lookupTask = nil
        needsLookup = false
        file = nil
        playing = nil
        album = nil
        MotionCoverCenter.shared.unregister(self)
    }

    fileprivate func setPlaying(_ on: Bool) {
        let wanted = on ? file : nil
        if playing != wanted { playing = wanted }
    }

    // The player could not play the file: keep the still.
    func playbackFailed() {
        Log.shared.write("cover motion failed reason=playback")
        file = nil
        playing = nil
        MotionCoverCenter.shared.slotChanged()
    }

    // MARK: finding the video

    private func findVideo() async {
        let center = MotionCoverCenter.shared
        if isFake {
            if let url = await center.fakeVideo(), onScreen, !Task.isCancelled { found(url) }
            return
        }
        guard let album = album else { return }
        // A video kept with a downloaded album comes first: it plays with no network at all.
        if let kept = DownloadStore.shared.motionFile(albumKey: album.key, kind: .square) {
            if onScreen, !Task.isCancelled { found(kept) }
            return
        }
        // The user's own moving cover wins over Apple's (a video already on disk needs no Wi-Fi).
        let own = await OwnMotionCoverStore.shared.videoFile(
            artist: album.artist, album: album.name, tall: false,
            mayDownload: OwnMotionCoverStore.mayDownload(network: network()))
        if let own = own {
            if onScreen, !Task.isCancelled { found(own) }
            return
        }
        guard onScreen, !Task.isCancelled else { return }
        switch await center.service.status(albumKey: album.key, kind: .square) {
        case .file(let url):
            if onScreen, !Task.isCancelled { found(url) }
        case .noMotion:
            return
        case .unknown:
            needsLookup = true
            startLookupIfAllowed()
        }
    }

    private func found(_ url: URL) {
        file = url
        needsLookup = false
        MotionCoverCenter.shared.slotChanged()
    }

    // Called again by the center when playing becomes allowed again (e.g. Low Power Mode ends).
    func retryLookupIfWaiting() {
        if needsLookup && lookupTask == nil { startLookupIfAllowed() }
    }

    // After the cover stayed on screen for a second: ask for the video, if the rules allow a download.
    private func startLookupIfAllowed() {
        guard onScreen, needsLookup, lookupTask == nil, let album = album else { return }
        let center = MotionCoverCenter.shared
        guard MotionRules.mayFetch(center.conditions, network: network()) else { return }
        lookupTask = Task { [weak self] in
            // The one cancellable wait: a cover scrolled past quickly never reaches Apple.
            try? await Task.sleep(nanoseconds: UInt64(MotionRules.lookupDelaySeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.lookup(album, center: center)
        }
    }

    private func lookup(_ album: MotionAlbum, center: MotionCoverCenter) async {
        // Conditions may have changed during the second.
        guard onScreen, MotionRules.mayFetch(center.conditions, network: network()) else {
            lookupTask = nil
            return
        }
        guard await center.gate.enter() else {
            lookupTask = nil
            return
        }
        defer { center.gate.leave() }
        guard onScreen, !Task.isCancelled else {
            lookupTask = nil
            return
        }
        let url = await center.service.videoFile(
            albumKey: album.key, artist: album.artist, album: album.name, kind: .square,
            side: MotionRules.videoSide, logName: "cover motion")
        if let url = url {
            Log.shared.write("cover motion fetch result=ok")
            if onScreen { found(url) }
        } else {
            let known = await center.service.status(albumKey: album.key, kind: .square)
            Log.shared.write("cover motion fetch result=\(known == .noMotion ? "none" : "failed")")
            needsLookup = false     // either way, not again while this cover stays on screen
        }
        lookupTask = nil
    }
}
