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
    // One item per kind, in StorageKind.allCases order. Slow (walks folders): call off the main thread.
    static func measure() -> [StorageItem] {
        return StorageKind.allCases.map { StorageItem(kind: $0, bytes: 0) }   // TODO(builder C)
    }

    // Space left on the phone for important files; nil when unknown.
    static func freeBytes() -> Int64? {
        return nil   // TODO(builder C)
    }
}
