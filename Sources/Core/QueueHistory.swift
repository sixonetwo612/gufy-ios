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
final class QueueHistory {
    // Replaced by a memory-only history in fake mode (AppModel).
    static var shared = QueueHistory(file: QueueHistory.defaultFile())
    static let limit = 20
    static let maxTracks = 300

    private(set) var entries: [EarlierQueue] = []
    private let file: URL?

    // Application Support/earlier-queues.json.
    static func defaultFile() -> URL? {
        // TODO(queue-history builder)
        return nil
    }

    init(file: URL?) {
        self.file = file
        // TODO(queue-history builder): load from file.
    }

    // Called by PlayerModel just before a new queue replaces this one.
    func record(tracks: [Track], index: Int, now: Date = Date()) {
        // TODO(queue-history builder)
    }

    func remove(id: UUID) {
        // TODO(queue-history builder)
    }

    func clear() {
        // TODO(queue-history builder)
    }

    // The name shown for a queue. All songs on one album (same albumKey) -> that album's name.
    // Else the distinct artists (shownArtist) in queue order: one -> "A", two -> "A and B",
    // more -> "A, B and more". No songs -> "Queue".
    static func title(for tracks: [Track]) -> String {
        // TODO(queue-history builder)
        return "Queue"
    }
}
