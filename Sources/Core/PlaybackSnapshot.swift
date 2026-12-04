import Foundation

// The last queue, saved so the app can bring it back (paused) after iOS closed it.
// Plain data and plain rules, so they can be tested without any audio.
struct PlaybackSnapshot: Codable, Equatable {
    var tracks: [Track]          // the queue in play order (cut down to a window around the song)
    var index: Int               // the song that was current
    var shuffled: Bool
    var repeatMode: String       // RepeatMode raw value
}

enum PlaybackSnapshotRules {
    // Never save more than this many songs; a huge library shuffle would make a huge file.
    static let maxTracks = 300
    // How many songs before the current one are kept when the queue has to be cut.
    static let keepBefore = 30

    // The snapshot of a queue, or nil when there is nothing playing.
    static func make(from queue: PlayQueue) -> PlaybackSnapshot? {
        guard queue.current != nil else { return nil }
        var tracks = queue.items.map { $0.track }
        var index = queue.index
        if tracks.count > maxTracks {
            let first = max(0, min(index - keepBefore, tracks.count - maxTracks))
            tracks = Array(tracks[first..<(first + maxTracks)])
            index -= first
        }
        return PlaybackSnapshot(tracks: tracks, index: index, shuffled: queue.isShuffled,
                                repeatMode: queue.repeatMode.rawValue)
    }

    // The queue to start from after a launch. nil when the snapshot is empty or damaged.
    static func queue(from snapshot: PlaybackSnapshot) -> PlayQueue? {
        guard snapshot.tracks.indices.contains(snapshot.index) else { return nil }
        let mode = RepeatMode(rawValue: snapshot.repeatMode) ?? .off
        return PlayQueue.restored(tracks: snapshot.tracks, index: snapshot.index,
                                  shuffled: snapshot.shuffled, repeatMode: mode)
    }

    // A short text that changes when the queue or the current song changes (not with the position),
    // so the file is only written again when it has to be.
    static func signature(of queue: PlayQueue) -> String {
        return "\(queue.items.count)|\(queue.current?.id ?? -1)|\(queue.index)|\(queue.isShuffled)|\(queue.repeatMode.rawValue)"
    }

    // Where to carry on: the saved spot when it belongs to this song and is not at the very end.
    static func resumePosition(saved: Double, savedKey: String?, trackKey: String, durationMs: Int?) -> Double {
        guard savedKey == trackKey, saved.isFinite, saved > 0 else { return 0 }
        if let ms = durationMs, ms > 0, saved >= Double(ms) / 1000.0 - 3 { return 0 }
        return saved
    }
}

// Reads and writes the snapshot file and the small "where I was" note.
final class PlaybackSnapshotStore {
    private let fileURL: URL
    private let defaults: UserDefaults
    private static let positionKey = "lastSessionPosition"
    private static let trackKey = "lastSessionTrack"

    init(fileURL: URL, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        self.defaults = defaults
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("last-session.json")
    }

    func save(_ snapshot: PlaybackSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func load() -> PlaybackSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(PlaybackSnapshot.self, from: data)
    }

    func savePosition(_ seconds: Double, trackKey: String) {
        defaults.set(seconds, forKey: Self.positionKey)
        defaults.set(trackKey, forKey: Self.trackKey)
    }

    func loadPosition() -> (seconds: Double, trackKey: String?) {
        return (defaults.double(forKey: Self.positionKey), defaults.string(forKey: Self.trackKey))
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        defaults.removeObject(forKey: Self.positionKey)
        defaults.removeObject(forKey: Self.trackKey)
    }
}
