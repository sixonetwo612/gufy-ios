import Foundation

// Downloads (Phase 10): albums and playlists kept on the phone, for listening with no network.
//  - Core (plain Swift, unit tested): DownloadStore.swift (the saved list and the files), DownloadPlan.swift (rules).
//  - App: Sources/App/Downloads/ (DownloadsModel: the background URLSession; the Downloads screen; the button).
// Files live in Application Support/Gufy/Downloads (never Caches, which iOS may empty) and are excluded from
// iCloud backup. Logs never contain names, keys, addresses or file names: only counts, bytes and error codes.

// The version of each song that is downloaded (Settings → Downloads → Quality). Original by default.
enum DownloadQuality: String, CaseIterable, Codable, Identifiable {
    case original, high, smaller
    var id: String { rawValue }

    static let storageKey = "downloads.quality"

    var title: String {
        switch self {
        case .original: return "Original"
        case .high: return "High (320 kbps)"
        case .smaller: return "Smaller (192 kbps)"
        }
    }

    var variant: PlaybackVariant {
        switch self {
        case .original: return .original
        case .high: return .transcode(kbps: PlaybackQuality.highKbps)
        case .smaller: return .transcode(kbps: PlaybackQuality.smallerKbps)
        }
    }

    static func saved(_ defaults: UserDefaults = .standard) -> DownloadQuality {
        return defaults.string(forKey: storageKey).flatMap(DownloadQuality.init(rawValue:)) ?? .original
    }
}

// "Download quality on mobile data" (batch 7): the quality of songs that download without Wi-Fi. It never makes a
// download bigger than Download quality: the smaller of the two wins (original > high > smaller).
enum MobileDownloadQuality: String, CaseIterable, Identifiable {
    case same, high, smaller
    var id: String { rawValue }

    static let storageKey = "downloads.mobileQuality"

    var title: String {
        switch self {
        case .same: return "Same as on Wi-Fi"
        case .high: return "High (320 kbps)"
        case .smaller: return "Smaller (192 kbps)"
        }
    }

    static func saved(_ defaults: UserDefaults = .standard) -> MobileDownloadQuality {
        return defaults.string(forKey: storageKey).flatMap(MobileDownloadQuality.init(rawValue:)) ?? .same
    }

    // The quality to fetch a song in. On Wi-Fi or a cable always `base`.
    static func effective(base: DownloadQuality, mobile: MobileDownloadQuality, onMobileData: Bool) -> DownloadQuality {
        guard onMobileData else { return base }
        switch mobile {
        case .same: return base
        case .high: return base == .smaller ? .smaller : .high
        case .smaller: return .smaller
        }
    }
}

// The other download settings (UserDefaults keys, both false by default).
enum DownloadSettings {
    // "Use mobile data": download when not on Wi-Fi too (never in Low Data Mode).
    static let mobileDataKey = "downloads.mobileData"
    // "Offline mode": play only downloaded (or already cached) songs and never fetch songs from the server.
    static let offlineKey = "downloads.offline"
    // "Keep stem mixer data": also keep each downloaded song's stem mixer masks (on by default).
    static let keepMasksKey = "downloads.keepMasks"
}

enum DownloadKind: String, Codable {
    case album, playlist
}

// One album or playlist the listener asked to keep.
struct DownloadGroup: Codable, Equatable, Identifiable {
    var id: String { kind.rawValue + ":" + key }
    let kind: DownloadKind
    let key: String            // Album.id or Playlist.key
    var title: String          // shown on the Downloads screen only, never logged
    var subtitle: String       // the artist for an album, "" for a playlist
    var thumb: String?         // the cover path on the server
    var trackKeys: [String]    // Track.key, in play order
    let addedAt: Date
}

// One downloaded song file.
struct DownloadedSong: Codable, Equatable {
    let trackKey: String
    let variantTag: String     // PlaybackVariant.tag: "o", "t320" or "t192"
    let fileName: String       // inside DownloadStore.songsFolder
    let bytes: Int64
}

// How far along one group is.
struct DownloadProgress: Equatable {
    var done: Int              // songs of the group that are downloaded
    var total: Int             // songs in the group
    var bytes: Int64           // size of its downloaded songs
    var isComplete: Bool { total > 0 && done == total }
}

// Why downloading is waiting (shown on the Downloads screen and the button). Nil when it may run.
enum DownloadPause: String, Equatable {
    case noNetwork             // "Waiting for a connection"
    case lowDataMode           // "Paused in Low Data Mode"
    case needsWiFi             // "Waiting for Wi-Fi"
    case offlineMode           // "Paused: Offline mode is on"
}

// The one store the app uses. With -FakePlex (UI tests) it lives in a temporary folder that is emptied at launch,
// so screenshots never depend on an earlier run.
extension DownloadStore {
    static let shared: DownloadStore = {
        if ProcessInfo.processInfo.arguments.contains("-FakePlex") {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("FakeDownloads", isDirectory: true)
            try? FileManager.default.removeItem(at: tmp)
            return DownloadStore(folder: tmp)
        }
        return DownloadStore(folder: DownloadStore.defaultFolder())
    }()
}
