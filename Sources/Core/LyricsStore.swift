import Foundation

// One song's lyrics as found (or "none found"), exactly as it is saved on disk.
struct LyricsDocument: Codable, Equatable {
    enum Kind: String, Codable { case synced, plain, none }
    var kind: Kind
    var text: String          // raw LRC text or plain text; empty for "none"
    var source: String        // "plex", "lrclib", "gufy", "fake"; for "none": where it looked ("plex" or "plex+lrclib")
    var savedAt: Date
    // Both are optional so cache files written before word lyrics still load.
    var words: Bool? = nil        // true only for a Gufy server answer that has word stamps
    var checkedAt: Date? = nil    // when the Gufy server was last asked about this song

    // The lines to show.
    var lines: [LyricLine] {
        switch kind {
        case .synced: return LRC.parse(text)
        case .plain: return LRC.plain(text)
        case .none: return []
        }
    }
}

enum LyricsSettings {
    // The Settings switch "Find lyrics online" (on by default).
    static let onlineKey = "lyricsOnline"
    static func onlineEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        return defaults.object(forKey: onlineKey) as? Bool ?? true
    }
}

// The on-disk lyrics cache, one small JSON file per song (in Caches/lyrics), plus the
// translations of those lyrics, one file per song and language.
// "None found" is remembered for 30 days, then looked up again. File names are hashes, so
// no artist or title is in a file name.
final class LyricsStore {
    let folder: URL
    let noneLifetime: TimeInterval
    private let now: () -> Date
    private let manager = FileManager.default

    init(folder: URL, noneLifetime: TimeInterval = 30 * 24 * 3600, now: @escaping () -> Date = { Date() }) {
        self.folder = folder
        self.noneLifetime = noneLifetime
        self.now = now
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    static func defaultFolder() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("lyrics", isDirectory: true)
    }

    // Deletes every saved lyric, translation and the search index. Per-song sync offsets live in UserDefaults
    // (see LyricSync.key) so they stay. Lyrics are fetched again when a song needs them.
    func clearAll() {
        LyricsStore.indexLock.lock()
        defer { LyricsStore.indexLock.unlock() }
        for file in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? manager.removeItem(at: file)
        }
    }

    private func lyricsURL(_ trackKey: String) -> URL {
        folder.appendingPathComponent(Format.fnv1a64Hex("lyrics|" + trackKey) + ".json")
    }

    private func translationURL(_ trackKey: String, _ language: String) -> URL {
        folder.appendingPathComponent(Format.fnv1a64Hex("translation|\(trackKey)|\(language)") + ".tr.json")
    }

    // The saved lyrics of a song. An old "none found" marker counts as nothing (and is deleted).
    func load(trackKey: String) -> LyricsDocument? {
        let url = lyricsURL(trackKey)
        guard let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(LyricsDocument.self, from: data) else { return nil }
        if document.kind == .none, now().timeIntervalSince(document.savedAt) >= noneLifetime {
            try? manager.removeItem(at: url)
            return nil
        }
        return document
    }

    func save(_ document: LyricsDocument, trackKey: String) {
        guard let data = try? JSONEncoder().encode(document) else { return }
        try? data.write(to: lyricsURL(trackKey), options: .atomic)
        updateIndex(trackKey: trackKey, lines: document.lines.map { $0.text })
    }

    // MARK: Search index (Caches/lyrics/index.json): song key -> its lines, for searching inside lyrics.

    private static let indexLock = NSLock()

    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    private func readIndex() -> LyricIndex? {
        guard let data = try? Data(contentsOf: indexURL) else { return nil }
        return try? JSONDecoder().decode(LyricIndex.self, from: data)
    }

    private func writeIndex(_ index: LyricIndex) {
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    // Adds or replaces one song in the index (a song with no lines is removed). Nothing is
    // written when there is no index yet: it is built later by `searchIndex(rebuildFor:)`.
    private func updateIndex(trackKey: String, lines: [String]) {
        LyricsStore.indexLock.lock()
        defer { LyricsStore.indexLock.unlock() }
        guard var index = readIndex() else { return }
        index.set(trackKey: trackKey, lines: lines)
        writeIndex(index)
    }

    // The search index. When there is none yet (lyrics saved before it existed), it is built once
    // from the saved lyrics of `trackKeys`. Reads files, so call it off the main thread.
    func searchIndex(rebuildFor trackKeys: [String]) -> LyricIndex {
        LyricsStore.indexLock.lock()
        defer { LyricsStore.indexLock.unlock() }
        if let index = readIndex() { return index }
        var index = LyricIndex()
        for key in trackKeys {
            if let document = load(trackKey: key), document.kind != .none {
                index.set(trackKey: key, lines: document.lines.map { $0.text })
            }
        }
        writeIndex(index)
        return index
    }

    // The saved translation of a song's lines: one string per line of the lyrics ("" for a blank line).
    func loadTranslation(trackKey: String, language: String) -> [String]? {
        guard let data = try? Data(contentsOf: translationURL(trackKey, language)) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    func saveTranslation(_ lines: [String], trackKey: String, language: String) {
        guard let data = try? JSONEncoder().encode(lines) else { return }
        try? data.write(to: translationURL(trackKey, language), options: .atomic)
    }

    // Number of files in the cache (for tests).
    func fileCount() -> Int {
        return ((try? manager.contentsOfDirectory(atPath: folder.path)) ?? []).count
    }
}
