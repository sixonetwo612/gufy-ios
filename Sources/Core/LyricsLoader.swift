import Foundation

// The answer to "what are this song's lyrics?".
enum LyricsOutcome: Equatable {
    case found(LyricsDocument)
    case none          // looked everywhere that is allowed, nothing there
    case failed        // could not finish looking (network trouble); not remembered
}

protocol LyricsProviding {
    func lyrics(for track: Track, server: PlexServer?, online: Bool) async -> LyricsOutcome
}

// Why the Gufy server could not be asked (not signed in, or too slow).
enum ServerLyricsError: Error { case notSignedIn, timedOut }

// Finds lyrics: the disk cache, the Gufy server (word-timed), Plex (a lyrics Stream on the song), then LRCLIB.
// It runs only when the lyrics view is opened for a song, never in the background.
struct LyricsLoader: LyricsProviding {
    let store: LyricsStore
    let plex: PlexLyricsFetching
    let lrclib: LRCLibClient
    var now: () -> Date = { Date() }
    // The Gufy server (nil in -FakePlex mode and in tests that do not use it).
    var gufy: ServerLyricsFetching? = nil
    // A cached song without word times asks the Gufy server again after this long.
    var serverRecheck: TimeInterval = 24 * 3600
    // The longest the Gufy server may take to answer; past that it counts as an error.
    var serverTimeout: TimeInterval = 5

    func lyrics(for track: Track, server: PlexServer?, online: Bool) async -> LyricsOutcome {
        let lookedIn = online ? "plex+lrclib" : "plex"
        var askedServer = false
        if var saved = store.load(trackKey: track.key) {
            // 1. Word times from the Gufy server are final: no network at all.
            if saved.words == true { return .found(saved) }
            // 2. Anything else: ask the server at most once per `serverRecheck`.
            if let gufy = gufy, isDue(saved) {
                askedServer = true
                if case .success(let answer) = await ask(gufy, track.key) {
                    if let answer = answer, answer.words, !LRC.parse(answer.lyrics).isEmpty {
                        return save(serverDocument(answer), track)
                    }
                    // A "none" marker is replaced by any lyrics; other text is kept byte for byte.
                    if saved.kind == .none, let answer = answer, let doc = usableDocument(answer) {
                        return save(doc, track)
                    }
                    saved.checkedAt = now()
                    store.save(saved, trackKey: track.key)
                }
            }
            // A "none found" written while the online lookup was off is stale once it is on.
            if saved.kind != .none { return .found(saved) }
            if saved.source == lookedIn || !online { return .none }
        }

        var failed = false
        var plexPlain: String?
        // 3. The Gufy server first: timed lyrics are final, plain text is only a fallback.
        var serverPlain: LyricsDocument?
        var checked: Date?
        if let gufy = gufy, !askedServer {
            if case .success(let answer) = await ask(gufy, track.key) {
                checked = now()
                if let answer = answer, let doc = usableDocument(answer) {
                    if doc.kind == .synced { return save(doc, track) }
                    serverPlain = doc
                }
            }
        }

        // Plex: timed lyrics win; a plain file is kept in case nothing better turns up.
        if let server = server, !server.uri.isEmpty {
            do {
                for stream in try await plex.lyricStreams(server: server, trackKey: track.key) {
                    guard let text = try? await plex.lyricText(server: server, streamKey: stream.key) else {
                        failed = true
                        continue
                    }
                    if !LRC.parse(text).isEmpty {
                        return save(LyricsDocument(kind: .synced, text: text, source: "plex", savedAt: now(), checkedAt: checked), track)
                    }
                    if plexPlain == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        plexPlain = text
                    }
                }
            } catch {
                failed = true
            }
        }

        // LRCLIB, when allowed. A timed answer beats Plex's plain text.
        var onlinePlain: LyricsDocument?
        if online {
            do {
                if var found = try await lrclib.lyrics(for: track) {
                    found.checkedAt = checked
                    if found.kind == .synced { return save(found, track) }
                    onlinePlain = found
                }
            } catch {
                failed = true
            }
        }

        if var plain = serverPlain {
            plain.checkedAt = checked
            return save(plain, track)
        }
        if let text = plexPlain {
            return save(LyricsDocument(kind: .plain, text: text, source: "plex", savedAt: now(), checkedAt: checked), track)
        }
        if let plain = onlinePlain { return save(plain, track) }
        if failed { return .failed }
        store.save(LyricsDocument(kind: .none, text: "", source: lookedIn, savedAt: now(), checkedAt: checked), trackKey: track.key)
        return .none
    }

    // True when the server was never asked about this saved song, or not within `serverRecheck`.
    private func isDue(_ saved: LyricsDocument) -> Bool {
        guard let last = saved.checkedAt else { return true }
        return now().timeIntervalSince(last) >= serverRecheck
    }

    // A server answer as a saved document; nil when it holds no lyrics at all.
    private func usableDocument(_ answer: ServerSongLyrics) -> LyricsDocument? {
        if answer.lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        if answer.synced, !LRC.parse(answer.lyrics).isEmpty { return serverDocument(answer) }
        return LyricsDocument(kind: .plain, text: answer.lyrics, source: "gufy", savedAt: now(), words: false, checkedAt: now())
    }

    private func serverDocument(_ answer: ServerSongLyrics) -> LyricsDocument {
        LyricsDocument(kind: .synced, text: answer.lyrics, source: "gufy", savedAt: now(), words: answer.words, checkedAt: now())
    }

    // Asks the Gufy server, giving up after `serverTimeout`.
    private func ask(_ gufy: ServerLyricsFetching, _ key: String) async -> Result<ServerSongLyrics?, Error> {
        let limit = serverTimeout
        do {
            let answer: ServerSongLyrics? = try await withThrowingTaskGroup(of: ServerSongLyrics?.self) { group in
                group.addTask { try await gufy.songLyrics(key: key) }
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(max(0, limit) * 1_000_000_000))
                    throw ServerLyricsError.timedOut
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { return nil }
                return first
            }
            return .success(answer)
        } catch {
            return .failure(error)
        }
    }

    private func save(_ document: LyricsDocument, _ track: Track) -> LyricsOutcome {
        store.save(document, trackKey: track.key)
        return .found(document)
    }
}

// Made-up lyrics for the screenshot tests (-FakePlex): no network, no disk.
// The song's words are timed from 1 s, one line every 4 s, so a screenshot a few seconds in
// shows a highlighted line in the middle of the list.
struct FakeLyricsSource: LyricsProviding {
    // Test-only longer lyrics (-FakeLongLyrics): 60 lines, one every 1 s from 1 s, each long enough to wrap onto 2-3 rows.
    var long = false

    static var longLrc: String {
        var out = "[ar:Fake Artist]\n[ti:Fake Song]\n"
        for i in 0..<60 {
            let at = 1.0 + Double(i)
            let whole = Int(at)
            out += String(format: "[%02d:%02d.%02d]Long line %d: the lanterns drift slowly across the dark and quiet harbour tonight\n", whole / 60, whole % 60, Int((at - Double(whole)) * 100), i)
        }
        return out
    }

    static let lines = [
        "Lanterns on the water tonight",
        "Slow tide pulling us toward the light",
        "",
        "We were only passing through",
        "But the harbor knew your name",
        "Paper moons above the street",
        "Every window hums in tune",
        "",
        "Say it once and let it ring",
        "Silver lines across the bay",
        "Hold the quiet, hold it tight",
        "We will find the way by morning light",
        "Lanterns on the water tonight",
        "Slow tide pulling us toward the light",
    ]

    static var lrc: String {
        var out = "[ar:Fake Artist]\n[ti:Fake Song]\n"
        for (i, text) in lines.enumerated() {
            let seconds = 1 + i * 4
            // The first four lines carry word stamps (enhanced LRC) so the word highlight shows in the demo.
            if i < 4, !text.isEmpty {
                let pieces = text.split(separator: " ", omittingEmptySubsequences: true)
                var line = ""
                for (n, piece) in pieces.enumerated() {
                    let at = Double(seconds) + 3.2 * Double(n) / Double(pieces.count)
                    let whole = Int(at)
                    line += String(format: "<%02d:%02d.%02d>", whole / 60, whole % 60, Int((at - Double(whole)) * 100))
                    line += piece + (n < pieces.count - 1 ? " " : "")
                }
                out += String(format: "[%02d:%02d.00]%@\n", seconds / 60, seconds % 60, line)
                continue
            }
            out += String(format: "[%02d:%02d.00]%@\n", seconds / 60, seconds % 60, text)
        }
        return out
    }

    func lyrics(for track: Track, server: PlexServer?, online: Bool) async -> LyricsOutcome {
        return .found(LyricsDocument(kind: .synced, text: long ? FakeLyricsSource.longLrc : FakeLyricsSource.lrc, source: "fake", savedAt: Date()))
    }
}
