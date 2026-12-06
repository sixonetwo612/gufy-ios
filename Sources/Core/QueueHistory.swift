import Foundation

// Earlier queues (phase 12 batch 4): the last queues the user had before starting something new, so one can be
// brought back from the Queue page. Plain data plus a small JSON file; no audio here.
struct EarlierQueue: Codable, Identifiable, Equatable {
    let id: UUID
    let savedAt: Date
    let title: String
    let tracks: [Track]     // in play order (as the Queue page showed them)
    let index: Int          // the song that was playing
}

// Rules that must always hold (pinned by QueueHistoryTests):
// - `entries` is newest first and never holds more than `limit`.
// - A queue of fewer than 2 songs is not kept.
// - Recording the same songs in the same order as the newest entry replaces that entry (new index and date)
//   instead of adding a second one.
// - At most `maxTracks` songs are kept per entry: the ones around `index` (index moves with the cut).
// - A missing or broken file gives an empty history, never a crash. file nil = memory only (tests, -FakePlex).
final class QueueHistory: ObservableObject {
    // Replaced by a memory-only history in fake mode (AppModel).
    static var shared = QueueHistory(file: QueueHistory.defaultFile())
    static let limit = 20
    static let maxTracks = 300

    @Published private(set) var entries: [EarlierQueue] = []
    private let file: URL?
    // All file writes happen one after another on this background queue, shared by every history so a new one
    // loading the same file waits for pending saves first.
    private static let writer = DispatchQueue(label: "queue-history.write", qos: .utility)

    // Application Support/earlier-queues.json.
    static func defaultFile() -> URL? {
        let fm = FileManager.default
        guard let base = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true) else { return nil }
        return base.appendingPathComponent("earlier-queues.json")
    }

    init(file: URL?) {
        self.file = file
        guard let file = file else { return }
        let data = Self.writer.sync { try? Data(contentsOf: file) }
        do {
            guard let data = data else { return }
            entries = Array(try Self.decoder.decode([EarlierQueue].self, from: data).prefix(Self.limit))
        } catch {}   // missing or broken file: start empty
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    // Called by PlayerModel just before a new queue replaces this one.
    func record(tracks: [Track], index: Int, now: Date = Date()) {
        guard tracks.count >= 2 else { return }
        var kept = tracks
        var keptIndex = min(max(index, 0), tracks.count - 1)
        // Too long: keep a window of songs around the playing one.
        if tracks.count > Self.maxTracks {
            let start = min(max(keptIndex - Self.maxTracks / 2, 0), tracks.count - Self.maxTracks)
            kept = Array(tracks[start..<(start + Self.maxTracks)])
            keptIndex -= start
        }
        let entry = EarlierQueue(id: UUID(), savedAt: now, title: Self.title(for: kept), tracks: kept, index: keptIndex)
        var list = entries
        // Same songs in the same order as the newest entry: replace it.
        if let newest = list.first, newest.tracks.map({ $0.key }) == kept.map({ $0.key }) {
            list.removeFirst()
        }
        list.insert(entry, at: 0)
        entries = Array(list.prefix(Self.limit))
        save()
    }

    func remove(id: UUID) {
        guard entries.contains(where: { $0.id == id }) else { return }
        entries.removeAll { $0.id == id }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    // Write the current list to the file on the background queue (atomic, so a crash can't leave half a file).
    private func save() {
        guard let file = file else { return }
        let snapshot = entries
        Self.writer.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            do {
                let data = try encoder.encode(snapshot)
                try data.write(to: file, options: .atomic)
            } catch {}   // a failed save just means the old file stays
        }
    }

    // The name shown for a queue. All songs on one album (same albumKey) -> that album's name.
    // Else the distinct artists (shownArtist) in queue order: one -> "A", two -> "A and B",
    // more -> "A, B and more". No songs -> "Queue".
    static func title(for tracks: [Track]) -> String {
        guard let first = tracks.first else { return "Queue" }
        if tracks.allSatisfy({ $0.albumKey == first.albumKey }) && !first.album.isEmpty { return first.album }
        var artists: [String] = []
        for t in tracks where !artists.contains(t.shownArtist) { artists.append(t.shownArtist) }
        switch artists.count {
        case 1: return artists[0]
        case 2: return "\(artists[0]) and \(artists[1])"
        default: return "\(artists[0]), \(artists[1]) and more"
        }
    }
}
