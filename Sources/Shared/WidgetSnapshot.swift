import Foundation

// What the widgets, the Live Activity and the controls know about the music.
// The app writes it (small JSON plus a small cover picture) into the shared App Group
// folder, only when the song changes, play/pause flips or the mixes are rebuilt.
// Nothing reads it on a timer: the app asks WidgetKit to reload, and the widgets read it then.
// This file is compiled into BOTH the app and the widget extension.

// A colour with parts from 0 to 1.
struct WidgetTint: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
}

// Names the widgets use (the app asks WidgetKit to reload by these).
enum WidgetKinds {
    static let nowPlaying = "xyz.gufy.player.nowplaying"
    static let playPauseControl = "xyz.gufy.player.control.playpause"
    static let playMixControl = "xyz.gufy.player.control.playmix"
    static let nextControl = "xyz.gufy.player.control.next"
    static let previousControl = "xyz.gufy.player.control.previous"
    static let likeControl = "xyz.gufy.player.control.like"
    static let shuffleControl = "xyz.gufy.player.control.shuffle"
    static let bigHome = "xyz.gufy.player.bighome"          // Batch 8: large home screen widget
    static let moodButton = "xyz.gufy.player.moodbutton"    // Batch 8: lock screen mood button
}

struct WidgetSong: Codable, Equatable, Hashable {
    var id: String               // the song's Plex key
    var title: String
    var artist: String
    var album: String
    var coverFile: String?       // file name (not a path) in the shared folder; nil = no picture
    var tint: WidgetTint?        // the cover's main colour
}

struct WidgetSnapshot: Codable, Equatable {
    var current: WidgetSong?     // the song playing now, or the last one played
    var isPlaying: Bool
    var recent: [WidgetSong]     // up to 4 songs played before the current one, newest first
    var topMixName: String?      // the first "Made for you" mix
    var topMixID: String?
    var isLiked: Bool?           // the current song's heart; nil = not known
    var upNext: [WidgetSong]? = nil  // Batch 8: up to 3 songs after the current one, in play order; nil = older app version

    static let upNextLimit = 3

    static let recentLimit = 4
    static let empty = WidgetSnapshot(current: nil, isPlaying: false, recent: [], topMixName: nil, topMixID: nil)

    // The snapshot after a new song starts: the old current song moves to the front of `recent`
    // (without doubles, at most 4).
    func startingSong(_ song: WidgetSong, isPlaying: Bool) -> WidgetSnapshot {
        var copy = self
        var list: [WidgetSong] = []
        if let old = current, old.id != song.id { list.append(old) }
        list.append(contentsOf: recent)
        var seen = Set<String>([song.id])
        copy.recent = []
        for item in list where !seen.contains(item.id) {
            seen.insert(item.id)
            copy.recent.append(item)
            if copy.recent.count == WidgetSnapshot.recentLimit { break }
        }
        copy.current = song
        copy.isPlaying = isPlaying
        copy.isLiked = nil       // it belonged to the old song
        return copy
    }

    // Some made-up music for previews, the widget gallery and screenshots.
    static let sample = WidgetSnapshot(
        current: WidgetSong(id: "s1", title: "Night Orchard", artist: "Velvet Harbor", album: "Late Bloom",
                            coverFile: nil, tint: WidgetTint(r: 0.62, g: 0.2, b: 0.55)),
        isPlaying: true,
        recent: [
            WidgetSong(id: "s2", title: "Paper Lanterns", artist: "Mira Vale", album: "Small Hours",
                       coverFile: nil, tint: WidgetTint(r: 0.2, g: 0.45, b: 0.7)),
            WidgetSong(id: "s3", title: "Slow Static", artist: "The Tidewater", album: "Glass Coast",
                       coverFile: nil, tint: WidgetTint(r: 0.75, g: 0.45, b: 0.2)),
            WidgetSong(id: "s4", title: "Honey Road", artist: "Juno Park", album: "Afterglow",
                       coverFile: nil, tint: WidgetTint(r: 0.3, g: 0.6, b: 0.35)),
        ],
        topMixName: "Late-night loop", topMixID: "onrepeat")
}

// Reads and writes the snapshot and cover pictures in one folder.
struct WidgetStore {
    let folder: URL

    // The store in the App Group folder, or nil when there is no group.
    static var shared: WidgetStore? {
        return SharedContainer.url.map { WidgetStore(folder: $0) }
    }

    var snapshotURL: URL { folder.appendingPathComponent("widget-snapshot.json") }

    func coverURL(_ name: String) -> URL {
        // Only a plain file name is ever used.
        return folder.appendingPathComponent((name as NSString).lastPathComponent)
    }

    func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }
        return WidgetSnapshot.decode(data)
    }

    func write(_ snapshot: WidgetSnapshot) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try snapshot.encoded().write(to: snapshotURL, options: .atomic)
    }

    func hasCover(_ name: String) -> Bool {
        return FileManager.default.fileExists(atPath: coverURL(name).path)
    }

    func writeCover(_ data: Data, name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: coverURL(name), options: .atomic)
    }

    // Deletes cover files that no song in the snapshot (or `extra`) uses any more.
    func removeCovers(keeping snapshot: WidgetSnapshot, extra: Set<String> = []) {
        var keep = extra
        for song in ([snapshot.current].compactMap { $0 } + snapshot.recent) {
            if let name = song.coverFile { keep.insert(name) }
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where file.hasPrefix("cover-") && !keep.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }
}

extension WidgetSnapshot {
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) -> WidgetSnapshot? {
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}
