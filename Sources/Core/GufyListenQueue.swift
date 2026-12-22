import Foundation

// How a listened song ended, for the server's own learning.
enum ListenEnding: String, Codable, Equatable {
    case finished                    // played to its end (plain or gapless change, or the queue ran out)
    case skipped                     // the listener left it
    case mixedOut = "mixed_out"      // handed over by a blend or crossfade
}

// One finished listen waiting to be sent to the user's Gufy server.
// The id is made once, when the listen is queued, so sending it again is safe.
struct GufyListen: Codable, Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String?
    var seconds: Int
    var playedAt: Int          // seconds since 1970
    var ended: ListenEnding?   // how it ended (nil = not known)
    var endPosition: Double?   // seconds into the song when it ended (0 to 21600, one decimal)

    init(id: String = UUID().uuidString, title: String, artist: String, album: String?, seconds: Int, playedAt: Int,
         ended: ListenEnding? = nil, endPosition: Double? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.seconds = seconds
        self.playedAt = playedAt
        self.ended = ended
        self.endPosition = endPosition.flatMap { GufyListen.cleanPosition($0) }
    }

    // 0 to 21600 seconds, one decimal; nil when not a number.
    static func cleanPosition(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        return (min(max(value, 0), 21_600) * 10).rounded() / 10
    }

    // Tidies the text the way the server wants it (1 to 200 characters, no control
    // characters, no space at either end) and keeps the seconds in range (1 to 21600).
    // Returns nil when there is nothing sensible to send.
    static func make(title: String, artist: String, album: String?, seconds: Int, playedAt: Date,
                     now: Date, ended: ListenEnding? = nil, endPosition: Double? = nil) -> GufyListen? {
        guard let title = clean(title), let artist = clean(artist) else { return nil }
        guard seconds >= 1 else { return nil }
        // A clock a little ahead is fine; the server refuses more than 5 minutes ahead.
        let time = min(Int(playedAt.timeIntervalSince1970), Int(now.timeIntervalSince1970))
        return GufyListen(title: title, artist: artist, album: album.flatMap(clean),
                          seconds: min(seconds, 21_600), playedAt: time,
                          ended: ended, endPosition: endPosition)
    }

    private static func clean(_ text: String) -> String? {
        let kept = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: kept)
        let trimmed = String(view).trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        return String(trimmed.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// What goes over the wire for one listen. Exactly these keys: the server refuses any other.
struct GufyListenWire: Encodable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let seconds: Int
    let playedAt: Int
    let ended: ListenEnding?
    let endPosition: Double?

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, seconds, ended
        case playedAt = "played_at"
        case endPosition = "end_position"
    }

    // `withEndings` false leaves `ended` and `end_position` out (a server that does not know them yet).
    init(_ listen: GufyListen, withEndings: Bool = true) {
        id = listen.id
        title = listen.title
        artist = listen.artist
        album = listen.album
        seconds = listen.seconds
        playedAt = listen.playedAt
        ended = withEndings ? listen.ended : nil
        endPosition = withEndings ? listen.endPosition : nil
    }
}

// The listens waiting for the server, kept in one JSON file so a closed app loses nothing.
// At most 2000 are kept (the oldest go first) and nothing older than 30 days is ever sent.
final class GufyListenQueue: @unchecked Sendable {
    static let mostKept = 2000
    static let batchSize = 200                       // the server takes 1 to 200 per call
    static let oldestSeconds = 30 * 86_400

    private let file: URL?
    private let now: () -> Date
    private let lock = NSLock()
    private var items: [GufyListen] = []

    // `file` nil keeps everything in memory only (the demo and some tests).
    init(file: URL?, now: @escaping () -> Date = { Date() }) {
        self.file = file
        self.now = now
        if let file = file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([GufyListen].self, from: data) {
            items = saved
        }
    }

    static func defaultFile() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("gufy-listens.json")
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return items.count
    }

    // Adds one listen at the end; drops the oldest when over the limit.
    func add(_ listen: GufyListen) {
        lock.lock()
        defer { lock.unlock() }
        items.append(listen)
        if items.count > Self.mostKept { items.removeFirst(items.count - Self.mostKept) }
        save()
    }

    // The next listens to send (at most one batch), after throwing away the ones over 30 days old.
    func nextBatch() -> [GufyListen] {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = Int(now().timeIntervalSince1970) - Self.oldestSeconds
        let kept = items.filter { $0.playedAt >= cutoff }
        if kept.count != items.count {
            items = kept
            save()
        }
        return Array(items.prefix(Self.batchSize))
    }

    // Takes out the listens that were sent (or given up on).
    func remove(ids: [String]) {
        lock.lock()
        defer { lock.unlock() }
        let gone = Set(ids)
        items.removeAll { gone.contains($0.id) }
        save()
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        items = []
        save()
    }

    // Called with the lock held.
    private func save() {
        guard let file = file else { return }
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: file, options: .atomic)
        }
    }
}
