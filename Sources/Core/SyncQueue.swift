import Foundation

// What the app tells Plex about listening.
protocol PlexSyncing: Sendable {
    func scrobble(server: PlexServer, key: String) async throws
    func rate(server: PlexServer, key: String, rating: Int) async throws
}

// One thing waiting to be sent to Plex.
struct SyncItem: Codable, Equatable {
    let kind: String      // "scrobble" or "rate"
    let key: String       // the song's ratingKey
    let rating: Int       // only for "rate": 10 = liked, -1 = cleared

    static func scrobble(_ key: String) -> SyncItem { SyncItem(kind: "scrobble", key: key, rating: 0) }
    static func rate(_ key: String, _ rating: Int) -> SyncItem { SyncItem(kind: "rate", key: key, rating: rating) }
}

enum SyncOutcome: Equatable {
    case sent        // Plex has it
    case queued      // no connection (or Plex had a hiccup): kept to try again later
    case rejected    // Plex said no (a real HTTP error): dropped
}

// Scrobbles and ratings that could not be sent yet, kept in a small file so they survive
// a restart. Sending happens only at real events (a play counted, a like, the network
// coming back, the app opening): never on a timer.
actor SyncQueue {
    static let limit = 500

    private let file: URL?
    private var items: [SyncItem] = []
    private var flushing = false

    init(file: URL?) {
        self.file = file
        if let file = file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([SyncItem].self, from: data) {
            items = saved
        }
    }

    func pending() -> [SyncItem] { items }

    func enqueue(_ item: SyncItem) {
        // Only the newest rating of a song matters.
        if item.kind == "rate" { items.removeAll { $0.kind == "rate" && $0.key == item.key } }
        items.append(item)
        if items.count > SyncQueue.limit { items.removeFirst(items.count - SyncQueue.limit) }
        save()
    }

    // Tries to send the item (and anything waiting before it) now.
    func send(_ item: SyncItem, server: PlexServer, using sync: PlexSyncing) async -> SyncOutcome {
        enqueue(item)
        let dropped = await flush(server: server, using: sync)
        if dropped.contains(item) { return .rejected }
        return items.contains(item) ? .queued : .sent
    }

    // Sends the waiting items in order. Stops at the first one that cannot be sent right
    // now; an item Plex refuses for good (a 4xx) is dropped. Returns the dropped ones.
    @discardableResult
    func flush(server: PlexServer, using sync: PlexSyncing) async -> [SyncItem] {
        if flushing { return [] }
        flushing = true
        defer { flushing = false }
        var dropped: [SyncItem] = []
        while let item = items.first {
            do {
                if item.kind == "rate" {
                    try await sync.rate(server: server, key: item.key, rating: item.rating)
                } else {
                    try await sync.scrobble(server: server, key: item.key)
                }
                remove(item)
            } catch {
                if SyncQueue.isPermanent(error) {
                    dropped.append(item)
                    remove(item)
                } else {
                    break
                }
            }
        }
        return dropped
    }

    // An HTTP answer in the 400s means Plex will never take it (a song that is gone, say).
    // No answer, a 5xx or a sign-in problem (401/403/408/429) is worth another try later.
    static func isPermanent(_ error: Error) -> Bool {
        guard let status = (error as? PlexError)?.status else { return false }
        return (400..<500).contains(status) && ![401, 403, 408, 429].contains(status)
    }

    private func remove(_ item: SyncItem) {
        if let at = items.firstIndex(of: item) { items.remove(at: at) }
        save()
    }

    private func save() {
        guard let file = file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: file, options: .atomic) }
    }
}
