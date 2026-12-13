import Foundation
import SwiftUI

// The numbers and the Clear buttons behind Settings > Downloads > Storage. Rules: Core/StorageReport.swift.
// Measuring and deleting run in detached tasks (off the main thread). Nothing runs on a timer: the page
// measures when it opens and after each clear.
@MainActor
final class StorageModel: ObservableObject {
    @Published private(set) var items: [StorageItem] = StorageKind.allCases.map { StorageItem(kind: $0, bytes: 0) }
    @Published private(set) var freeBytes: Int64?
    @Published private(set) var measured = false
    // The kind being cleared right now (its button waits).
    @Published private(set) var clearing: StorageKind?
    // A short line under a row after a clear, e.g. "Not cleared: in use". Reset by the next clear of that kind.
    @Published private(set) var notes: [StorageKind: String] = [:]

    private weak var player: PlayerModel?
    private weak var karaoke: KaraokeModel?
    private weak var stemMixer: StemMixerModel?

    // The view hands over the models that know what is in use.
    func attach(player: PlayerModel, karaoke: KaraokeModel, stemMixer: StemMixerModel) {
        self.player = player
        self.karaoke = karaoke
        self.stemMixer = stemMixer
    }

    var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    func bytes(_ kind: StorageKind) -> Int64 { items.first { $0.kind == kind }?.bytes ?? 0 }

    func refresh() async {
        let result = await Task.detached(priority: .utility) { () -> ([StorageItem], Int64?) in
            return (StorageReport.measure(), StorageReport.freeBytes())
        }.value
        items = result.0
        freeBytes = result.1
        measured = true
        Log.shared.write("storage measured total=\(totalBytes) free=\(freeBytes ?? -1)")
    }

    // Clears one kind through its owner, then measures again.
    func clear(_ kind: StorageKind) async {
        guard kind.canClear, clearing == nil else { return }
        clearing = kind
        notes[kind] = nil
        let before = bytes(kind)
        switch kind {
        case .downloads:
            break   // never cleared here
        case .songs:
            if let player = player {
                let keep = player.songCacheKeysToKeep()
                let cache = player.songCache
                await Task.detached(priority: .utility) { cache.clear(protecting: keep) }.value
                notes[kind] = "Kept the song playing and the next one"
            }
        case .covers:
            await CoverStore.shared.clearAll()
            await CoverColorStore.shared.clearAll()
            await Task.detached(priority: .utility) { TallCoverMaker.shared.clearAll() }.value
        case .motion:
            await OwnMotionCoverStore.shared.clearAll()
            await ArtStore.shared.clearAll()
            let folder = MotionCache.defaultFolder()
            await Task.detached(priority: .utility) { StorageReport.empty(folder: folder) }.value
        case .lyrics:
            // Lyric sync offsets live in settings (UserDefaults), not in this folder, so they stay.
            await Task.detached(priority: .utility) {
                LyricsStore(folder: LyricsStore.defaultFolder()).clearAll()
            }.value
        case .sound:
            // Karaoke or the stem mixer may be reading these files right now: leave them alone then.
            let inUse = (karaoke?.mode ?? .normal) != .normal || !(stemMixer?.levels.isFlat ?? true)
                || (stemMixer?.engaged ?? false)
            if inUse {
                notes[kind] = "Not cleared: karaoke or stems are in use"
            } else {
                await Task.detached(priority: .utility) {
                    MaskStore().clearAll()
                    VoiceStore().clearAll()
                }.value
            }
        case .blends:
            let kept = await Task.detached(priority: .utility) { BlendFiles.clearUnused() }.value
            if kept > 0 { notes[kind] = "Kept the blend that is lined up" }
        case .other:
            await Task.detached(priority: .utility) { StorageModel.clearOther() }.value
        }
        clearing = nil
        await refresh()
        Log.shared.write("storage cleared kind=\(kind.rawValue) before=\(before) after=\(bytes(kind))")
    }

    // Every Clear button except Downloads, one after the other.
    func clearAll() async {
        for kind in StorageKind.allCases where kind.canClear {
            await clear(kind)
        }
    }

    // Other: only the items Gufy is known to make in Caches and the temp folder (see StorageReport), never the sleep tone or
    // anything touched in the last 10 minutes (something may be writing it). Anything else is left alone.
    nonisolated private static func clearOther() {
        let recent: TimeInterval = 10 * 60
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        StorageReport.empty(folder: caches, skipNewerThan: recent, only: StorageReport.isKnownOtherCacheItem)
        StorageReport.empty(folder: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
                            skipNewerThan: recent, only: StorageReport.isKnownTempItem)
    }
}
