import Foundation
import os

// The stem mixer's plain pieces: what the audio thread shares with the main thread, which sample
// rates and network states are allowed, the saved settings and the mask cache folder.
// (The model that drives them is StemMixerModel.swift; the maths is Core/StemMix.swift.)

// MARK: shared with the taps

// What every tap reads. Plain values in raw memory (a StemMaskWindow is only pointers and numbers).
struct StemSharedState {
    var token: Int = 0                    // the item that gets the mixer (0 = none)
    var ready: Bool = false               // true once masks for that item are in `window`
    var rate: Int = 0                     // the sample rate the masks are for
    var offsetSeconds: Double = 0         // song time = item time + this (after a blend or a gapless join)
    var levels = StemLevels()
    var stageOn: Bool = false             // Stage (the band around the head) is on
    var stageLayout = StageLayout()
    var stageLean: Bool = false           // Lean in to solo: the part you face gets louder
    var headYaw: Float = 0                // degrees, positive = head turned right (already smoothed)
    var window = StemMaskWindow()
}

struct StemSharedPointers {
    var lock: UnsafeMutablePointer<os_unfair_lock>
    var state: UnsafeMutablePointer<StemSharedState>
}

// One for the whole app. The main thread changes it under the lock (a few words, so the lock is
// held for a moment); the audio thread only try-locks and holds the lock for the whole stem stage.
// So when a `set...` call returns, the audio thread is no longer reading anything it replaced, and the
// caller may free the old mask memory.
final class StemShared {
    static let shared = StemShared()
    let pointers: StemSharedPointers

    private init() {
        let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        let state = UnsafeMutablePointer<StemSharedState>.allocate(capacity: 1)
        state.initialize(to: StemSharedState())
        pointers = StemSharedPointers(lock: lock, state: state)
    }

    // Main thread: which item gets the mixer. Always forgets the old masks (they were another song's).
    func setItem(token: Int, offsetSeconds: Double = 0) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.token = token
        p.state.pointee.offsetSeconds = offsetSeconds
        p.state.pointee.ready = false
        p.state.pointee.rate = 0
        p.state.pointee.window = StemMaskWindow()
        os_unfair_lock_unlock(p.lock)
    }

    // Main thread: the four levels the taps use.
    func setLevels(_ levels: StemLevels) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.levels = levels
        os_unfair_lock_unlock(p.lock)
    }

    // Main thread: Stage on or off, and where each part stands.
    func setStage(on: Bool, layout: StageLayout, lean: Bool) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.stageOn = on
        p.state.pointee.stageLayout = layout
        p.state.pointee.stageLean = lean
        os_unfair_lock_unlock(p.lock)
    }

    // Any thread (the head tracker's): the smoothed head yaw in degrees. A few words under the lock.
    func setHeadYaw(_ yaw: Float) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.headYaw = yaw
        os_unfair_lock_unlock(p.lock)
    }

    // Main thread: the masks around the playing spot. Free any block memory this no longer
    // points to only AFTER this returns.
    func setWindow(_ window: StemMaskWindow, rate: Int) {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.window = window
        p.state.pointee.rate = rate
        p.state.pointee.ready = true
        os_unfair_lock_unlock(p.lock)
    }

    // Main thread: no masks any more (the taps go back to the plain sound).
    func clearWindow() {
        let p = pointers
        os_unfair_lock_lock(p.lock)
        p.state.pointee.ready = false
        p.state.pointee.rate = 0
        p.state.pointee.window = StemMaskWindow()
        os_unfair_lock_unlock(p.lock)
    }
}

// The two stage looks the sheet offers.
enum StagePreset: String, CaseIterable {
    case around = "Around"
    case wide = "Wide"

    var layout: StageLayout { self == .wide ? .wide : .around }
}

// MARK: rates

enum StemRates {
    // The sample rates the Gufy server makes masks for.
    static let supported = [44100, 48000, 88200, 96000]

    // The transform size and hop for a rate (as the server made the masks), or nil for an unsupported rate.
    static func layout(rate: Int) -> (size: Int, hop: Int)? {
        switch rate {
        case 44100, 48000: return (2048, 512)
        case 88200, 96000: return (4096, 1024)
        default: return nil
        }
    }

    // Reads a server answer as masks for a song at `rate` (worked out from another rate's masks when it holds
    // those). Nil when it cannot be read or does not fit.
    static func masks(_ data: Data, rate: Int) -> MaskFile? {
        guard let layout = layout(rate: rate) else { return nil }
        return (try? MaskFile(data: data))?.fitted(to: rate, size: layout.size, hop: layout.hop)
    }

    // The mask slice for a song time: Int(t * rate) / hop.
    static func slice(atSeconds t: Double, rate: Int, hop: Int) -> Int {
        guard hop > 0, t.isFinite, t > 0 else { return 0 }
        return Int(t * Double(rate)) / hop
    }
}

// MARK: the network rule

enum StemFetchRule {
    enum Decision: Equatable {
        case nothing      // the levels are flat: the mixer is not used, so nothing is fetched
        case useCache     // the masks are already on the phone: use them on any network
        case download     // allowed to fetch now
        case wifiOnly     // would fetch, but the network is mobile data (or Low Data Mode) and not allowed
        case offline      // no network
    }

    // Pure. Fetch only when the levels are not flat. A cached file is used on any network. Otherwise
    // Wi-Fi is fine; mobile data (a hotspot too) only when the user turned on "Use on mobile data";
    // Low Data Mode always blocks (AutoMix's rule).
    static func decide(levelsFlat: Bool, cached: Bool, network: NetworkState, mobileData: Bool) -> Decision {
        if levelsFlat { return .nothing }
        if cached { return .useCache }
        if !network.isOnline { return .offline }
        if network.isConstrained { return .wifiOnly }
        if network.onWiFi && !network.isExpensive { return .download }
        return mobileData ? .download : .wifiOnly
    }
}

// MARK: saved settings

// The levels (kept across songs and launches) and the "Use on mobile data" switch.
struct StemSettingsStore {
    static let levelsKey = "stems.levels.v1"
    static let mobileDataKey = "stems.mobileData"
    static let stageOnKey = "stems.stage.on"
    static let stageWideKey = "stems.stage.wide"
    static let stageLeanKey = "stems.stage.lean"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // Saved levels, each clamped to 0...1; flat when nothing (or something unreadable) is saved.
    func loadLevels() -> StemLevels {
        guard let data = defaults.data(forKey: Self.levelsKey),
              let saved = try? JSONDecoder().decode(StemLevels.self, from: data) else { return .flat }
        return Self.clamped(saved)
    }

    func save(levels: StemLevels) {
        if let data = try? JSONEncoder().encode(levels) { defaults.set(data, forKey: Self.levelsKey) }
    }

    func loadMobileData() -> Bool {
        return defaults.object(forKey: Self.mobileDataKey) as? Bool ?? false
    }

    func save(mobileData: Bool) {
        defaults.set(mobileData, forKey: Self.mobileDataKey)
    }

    func loadStageOn() -> Bool {
        return defaults.object(forKey: Self.stageOnKey) as? Bool ?? false
    }

    func save(stageOn: Bool) {
        defaults.set(stageOn, forKey: Self.stageOnKey)
    }

    func loadStageLean() -> Bool {
        return defaults.object(forKey: Self.stageLeanKey) as? Bool ?? false
    }

    func save(stageLean: Bool) {
        defaults.set(stageLean, forKey: Self.stageLeanKey)
    }

    func loadStagePreset() -> StagePreset {
        return (defaults.object(forKey: Self.stageWideKey) as? Bool ?? false) ? .wide : .around
    }

    func save(stagePreset: StagePreset) {
        defaults.set(stagePreset == .wide, forKey: Self.stageWideKey)
    }

    static func clamped(_ l: StemLevels) -> StemLevels {
        func c(_ v: Float) -> Float { v.isFinite ? min(max(v, 0), 1) : 1 }
        return StemLevels(voice: c(l.voice), drums: c(l.drums), bass: c(l.bass), other: c(l.other))
    }
}

// MARK: the cache folder

// Caches/masks: one `<hash>-<rate>.gmb` per song and rate, oldest used removed once the folder is
// over 300 MB (same rule as the voices). The folder can be rebuilt any time.
struct MaskStore {
    let folder: URL
    // Masks kept with downloaded songs (Downloads/masks). Read as a second place to look; never written, evicted
    // or cleared from here. nil in tests that do not need it.
    let downloadedFolder: URL?

    init(folder: URL = MaskStore.defaultFolder(), downloadedFolder: URL? = nil) {
        self.folder = folder
        self.downloadedFolder = downloadedFolder
    }

    static func defaultDownloadedFolder() -> URL {
        return DownloadStore.defaultFolder().appendingPathComponent("masks", isDirectory: true)
    }

    static func defaultFolder() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("masks", isDirectory: true)
    }

    func url(hash: String, rate: Int) -> URL? {
        guard VoiceStore.isSafe(hash), StemRates.supported.contains(rate) else { return nil }
        return folder.appendingPathComponent("\(hash)-\(rate).gmb")
    }

    // The kept copy with a downloaded song, if there is one.
    private func downloadedURL(hash: String, rate: Int) -> URL? {
        guard let folder = downloadedFolder, VoiceStore.isSafe(hash), StemRates.supported.contains(rate) else { return nil }
        let file = folder.appendingPathComponent("\(hash)-\(rate).gmb")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    func has(hash: String, rate: Int) -> Bool {
        if downloadedURL(hash: hash, rate: rate) != nil { return true }
        guard let file = url(hash: hash, rate: rate) else { return false }
        return FileManager.default.fileExists(atPath: file.path)
    }

    // The cached bytes (and marks the file as just used), or nil.
    func load(hash: String, rate: Int) -> Data? {
        if let kept = downloadedURL(hash: hash, rate: rate),
           let data = try? Data(contentsOf: kept, options: .mappedIfSafe) { return data }
        guard let file = url(hash: hash, rate: rate),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return data
    }

    func save(_ data: Data, hash: String, rate: Int) {
        guard let file = url(hash: hash, rate: rate) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        evict(keeping: file.lastPathComponent)
    }

    // Deletes every cached mask file (made again the next time stems are used).
    func clearAll() {
        let manager = FileManager.default
        for file in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? manager.removeItem(at: file)
        }
    }

    func remove(hash: String, rate: Int) {
        if let file = url(hash: hash, rate: rate) { try? FileManager.default.removeItem(at: file) }
    }

    func evict(keeping: String? = nil) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var entries: [VoiceEntry] = []
        for file in files where file.pathExtension == "gmb" {
            let values = try? file.resourceValues(forKeys: Set(keys))
            entries.append(VoiceEntry(name: file.lastPathComponent, size: values?.fileSize ?? 0,
                                      date: values?.contentModificationDate ?? .distantPast))
        }
        for name in VoiceStore.namesToEvict(entries, cap: VoiceStore.capBytes, keep: keeping) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
