import Foundation

// The rules for moving covers inside the app, as plain functions so they can be unit tested.
// (The part that touches the screen and the network is MotionCoverCenter.)

// Which album a cover belongs to. Only covers that carry one can move.
struct MotionAlbum: Equatable {
    let key: String       // the album key (same one the lock screen uses, so the cache is shared)
    let artist: String
    let name: String

    init(key: String, artist: String, name: String) {
        self.key = key
        self.artist = artist
        self.name = name
    }

    // A song's album. Same key rule as the album grouping, so a song and its album page agree.
    init(track: Track) {
        self.key = track.albumKey.isEmpty ? "\(track.artist)|\(track.album)" : track.albumKey
        self.artist = track.artist.isEmpty ? track.trackArtist : track.artist
        self.name = track.album
    }

    init(album: Album) {
        self.key = album.id
        self.artist = album.artist
        self.name = album.title
    }
}

// Everything that decides whether any cover may move right now.
struct MotionConditions: Equatable {
    var appIsActive = true          // false in the background
    var lowPowerMode = false
    var thermalState = ProcessInfo.ThermalState.nominal
    var settingOn = true            // Settings > Moving covers

    var tooHot: Bool { thermalState == .serious || thermalState == .critical }
}

enum MotionRules {
    // At most this many videos play at once.
    static let maxPlaying = 6
    // A cover must stay on screen this long before Apple is asked about it.
    static let lookupDelaySeconds = 1.0
    // At most this many lookups / downloads at the same time.
    static let maxLookups = 2
    // The video size to fetch for in-app use (pixels on the smaller side).
    static let videoSide = 1000

    // Why covers must stay still, or nil when they may move. The order is the order of importance.
    static func pauseReason(_ c: MotionConditions) -> String? {
        if !c.settingOn { return "setting" }
        if !c.appIsActive { return "background" }
        if c.lowPowerMode { return "lowPower" }
        if c.tooHot { return "thermal" }
        return nil
    }

    static func mayPlay(_ c: MotionConditions) -> Bool {
        return pauseReason(c) == nil
    }

    // A new video may be downloaded only on Wi-Fi that is not expensive (a hotspot) and not in
    // Low Data Mode, and only while playing is allowed at all. Cached videos need none of this.
    static func mayFetch(_ c: MotionConditions, network: NetworkState) -> Bool {
        guard mayPlay(c) else { return false }
        return network.isOnline && network.onWiFi && !network.isExpensive && !network.isConstrained
    }

    // Which covers get one of the slots. `shownOrder` lists the covers that have a video ready,
    // the one shown longest ago first. The most recently shown win; the rest keep their still.
    static func winners<ID: Hashable>(shownOrder: [ID], limit: Int = maxPlaying) -> Set<ID> {
        guard limit > 0 else { return [] }
        return Set(shownOrder.suffix(limit))
    }
}

// What a cover's player should do when it finds itself stopped. A looping cover that is visible,
// in the foreground and wanted must always be playing; iOS can pause it behind our back (audio
// interruption, music starting, a stall), so every such event asks this.
enum MotionResume {
    struct State: Equatable {
        var wantsToPlay: Bool    // the cover is still started and not released
        var onScreen: Bool
        var appActive: Bool
        var paused: Bool         // the player says "paused" (not just waiting for data)
        var hasItem: Bool        // the player still has a video queued
    }
    enum Action: Equatable { case none, play, rebuild }

    // How many times a broken player is rebuilt before the still is kept.
    static let maxRebuilds = 3

    static func mayRebuild(attempts: Int) -> Bool { attempts < maxRebuilds }

    static func action(_ s: State) -> Action {
        guard s.wantsToPlay, s.onScreen, s.appActive else { return .none }
        if !s.hasItem { return .rebuild }
        return s.paused ? .play : .none
    }
}

// Lets at most `limit` lookups run at once; the others wait in line (no polling). A waiting
// lookup that is cancelled (its cover left the screen) is let go at once.
@MainActor
final class LookupGate {
    let limit: Int
    private(set) var active = 0
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    init(limit: Int) {
        self.limit = limit
    }

    var waiting: Int { waiters.count }

    // true: you may go (call `leave` when done). false: you were cancelled while waiting.
    func enter() async -> Bool {
        if Task.isCancelled { return false }
        if active < limit {
            active += 1
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                waiters.append((id: id, continuation: continuation))
            }
        } onCancel: {
            Task { @MainActor in self.cancelWaiter(id) }
        }
    }

    func leave() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.continuation.resume(returning: true)   // the place is handed on, `active` stays the same
        } else {
            active = max(0, active - 1)
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: false)
    }
}
