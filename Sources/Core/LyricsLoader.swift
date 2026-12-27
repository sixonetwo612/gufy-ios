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

// Finds lyrics: the disk cache first, then Plex (a lyrics Stream on the song), then LRCLIB.
// It runs only when the lyrics view is opened for a song, never in the background.
struct LyricsLoader: LyricsProviding {
    let store: LyricsStore
    let plex: PlexLyricsFetching
    let lrclib: LRCLibClient
    var now: () -> Date = { Date() }

    func lyrics(for track: Track, server: PlexServer?, online: Bool) async -> LyricsOutcome {
        let lookedIn = online ? "plex+lrclib" : "plex"
        if let saved = store.load(trackKey: track.key) {
            // A "none found" written while the online lookup was off is stale once it is on.
            if saved.kind != .none { return .found(saved) }
            if saved.source == lookedIn || !online { return .none }
        }

        var failed = false
        var plexPlain: String?

        // 1. Plex: timed lyrics win; a plain file is kept in case nothing better turns up.
        if let server = server, !server.uri.isEmpty {
            do {
                for stream in try await plex.lyricStreams(server: server, trackKey: track.key) {
                    guard let text = try? await plex.lyricText(server: server, streamKey: stream.key) else {
                        failed = true
                        continue
                    }
                    if !LRC.parse(text).isEmpty {
                        return save(LyricsDocument(kind: .synced, text: text, source: "plex", savedAt: now()), track)
                    }
                    if plexPlain == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        plexPlain = text
                    }
                }
            } catch {
                failed = true
            }
        }

        // 2. LRCLIB, when allowed. A timed answer beats Plex's plain text.
        var onlinePlain: LyricsDocument?
        if online {
            do {
                if let found = try await lrclib.lyrics(for: track) {
                    if found.kind == .synced { return save(found, track) }
                    onlinePlain = found
                }
            } catch {
                failed = true
            }
        }

        if let text = plexPlain {
            return save(LyricsDocument(kind: .plain, text: text, source: "plex", savedAt: now()), track)
        }
        if let plain = onlinePlain { return save(plain, track) }
        if failed { return .failed }
        store.save(LyricsDocument(kind: .none, text: "", source: lookedIn, savedAt: now()), trackKey: track.key)
        return .none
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
    // Test-only Japanese lyrics (-FakeForeignLyrics), our own words, to show the readings under them.
    var foreign = false

    static let foreignLrc = """
        [ar:Fake Artist]
        [ti:Fake Song]
        [00:01.00]静かな海の風
        [00:40.00]君の名前を呼んだ
        [00:44.00]ゆっくり歩こう
        [00:48.00]Stay with me tonight
        [00:52.00]東京に行きたい
        """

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
        return .found(LyricsDocument(kind: .synced, text: foreign ? FakeLyricsSource.foreignLrc : long ? FakeLyricsSource.longLrc : FakeLyricsSource.lrc, source: "fake", savedAt: Date()))
    }
}
