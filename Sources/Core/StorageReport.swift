import Foundation

// The Storage page (Settings > Downloads > Storage, phase 12 batch 7): how much space each kind of file takes, and a
// Clear button per cache. Rules that must always hold:
//  - Measuring and clearing run off the main thread.
//  - Clearing never removes Downloads (the page links to the Downloads screen for those), the listening history,
//    settings, lyric sync offsets, or the song playing now and the next ready one.
//  - A cleared cache is simply fetched again when needed; nothing else breaks.

enum StorageKind: String, CaseIterable, Identifiable {
    case downloads   // Application Support/Gufy/Downloads (songs, covers, motion)
    case songs       // Caches/songs: Songs kept ready
    case covers      // Caches/covers, Caches/TallCovers, cover colours
    case motion      // Caches/OwnMotion and the other moving-cover caches
    case lyrics      // Caches/lyrics
    case sound       // Caches/masks, Caches/voices (stems and voices)
    case blends      // Caches/blends (AutoMix)
    case other       // everything else in Caches and temp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .downloads: return "Downloads"
        case .songs: return "Songs kept ready"
        case .covers: return "Covers"
        case .motion: return "Moving covers"
        case .lyrics: return "Lyrics"
        case .sound: return "Stems and voices"
        case .blends: return "AutoMix blends"
        case .other: return "Other"
        }
    }

    var canClear: Bool { self != .downloads }
}

struct StorageItem: Equatable, Identifiable {
    let kind: StorageKind
    let bytes: Int64
    var id: String { kind.rawValue }
}

enum StorageReport {
    private static var caches: URL {
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    // The top-level names inside Caches that belong to a named kind (everything else counts as "Other").
    // These match the owners: SongCache, CoverStore + LockScreenArtwork, TallCoverMaker, CoverColorStore,
    // OwnMotionCoverStore, MotionCache, LyricsStore, MaskStore, VoiceStore, BlendFiles.
    static let namedCacheItems: Set<String> = [
        "songs", "covers", "TallCovers", "cover-colours.json", "OwnMotion", "motion",
        "lyrics", "masks", "voices", "blends",
    ]

    // Caches items that "Other" never deletes: the sleep tone that may be playing.
    static let keptOtherItems: Set<String> = ["tone.wav"]

    // The files and folders that make up one kind (Other has no fixed list: see otherItems).
    static func locations(for kind: StorageKind) -> [URL] {
        switch kind {
        case .downloads:
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            return [support.appendingPathComponent("Gufy", isDirectory: true).appendingPathComponent("Downloads", isDirectory: true)]
        case .songs: return [caches.appendingPathComponent("songs", isDirectory: true)]
        case .covers:
            return [caches.appendingPathComponent("covers", isDirectory: true),
                    caches.appendingPathComponent("TallCovers", isDirectory: true),
                    caches.appendingPathComponent("cover-colours.json")]
        case .motion:
            return [caches.appendingPathComponent("OwnMotion", isDirectory: true),
                    caches.appendingPathComponent("motion", isDirectory: true)]
        case .lyrics: return [caches.appendingPathComponent("lyrics", isDirectory: true)]
        case .sound:
            return [caches.appendingPathComponent("masks", isDirectory: true),
                    caches.appendingPathComponent("voices", isDirectory: true)]
        case .blends: return [caches.appendingPathComponent("blends", isDirectory: true)]
        case .other: return otherItems()
        }
    }

    // Every top-level item in Caches that no named kind owns, plus everything in the temp folder.
    static func otherItems() -> [URL] {
        let fm = FileManager.default
        let inCaches = (try? fm.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? []
        let inTemp = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
                                                  includingPropertiesForKeys: nil)) ?? []
        return inCaches.filter { !namedCacheItems.contains($0.lastPathComponent) } + inTemp
    }

    // Size on disk of a file, or of everything under a folder. A missing path is 0.
    // Uses the allocated size (what the phone really spends), falling back to the plain file size.
    static func bytes(at url: URL) -> Int64 {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder) else { return 0 }
        func size(of file: URL) -> Int64 {
            let values = try? file.resourceValues(forKeys: keys)
            return Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
        }
        if !isFolder.boolValue { return size(of: url) }
        guard let walker = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: []) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            let values = try? file.resourceValues(forKeys: keys)
            if values?.isRegularFile == true { total += size(of: file) }
        }
        return total
    }

    // Deletes everything inside a folder but keeps the folder itself, and skips items whose names are in `keeping`
    // and (when `skipNewerThan` is set) items changed within that many seconds. Returns how many items went.
    @discardableResult
    static func empty(folder: URL, keeping: Set<String> = [], skipNewerThan: TimeInterval? = nil) -> Int {
        let fm = FileManager.default
        var removed = 0
        for item in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if keeping.contains(item.lastPathComponent) { continue }
            // Never Apple's own caches or the app's URLCache folder (Caches/<bundle id>): they may be open right now,
            // and background download sessions keep their files there.
            let name = item.lastPathComponent
            if name.hasPrefix("com.apple.") || name == Bundle.main.bundleIdentifier { continue }
            if let limit = skipNewerThan,
               let date = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               Date().timeIntervalSince(date) < limit { continue }
            if (try? fm.removeItem(at: item)) != nil { removed += 1 }
        }
        return removed
    }

    // One item per kind, in StorageKind.allCases order. Slow (walks folders): call off the main thread.
    static func measure() -> [StorageItem] {
        return StorageKind.allCases.map { kind in
            StorageItem(kind: kind, bytes: locations(for: kind).reduce(Int64(0)) { $0 + bytes(at: $1) })
        }
    }

    // Space left on the phone for important files; nil when unknown.
    static func freeBytes() -> Int64? {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}
