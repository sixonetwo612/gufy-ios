import SwiftUI

// The app's "Suggest less / Never suggest" list (rules: Core/SuggestLess.swift).
// Saved as JSON in Application Support/suggest-less.json, written off the main thread. A copy goes into
// UserDefaults so the settings backup carries it. With -FakePlex nothing is written (memory only).
@MainActor
final class SuggestLessStore: ObservableObject {
    static let shared = SuggestLessStore(fake: ProcessInfo.processInfo.arguments.contains("-FakePlex"))
    static let backupKey = "suggest.held.v1"

    @Published private(set) var list = SuggestLess()
    // Goes up with every change, so shelves and mixes know to pick again.
    @Published private(set) var version = 0

    private let file: URL?
    private let defaults: UserDefaults
    // One queue, so writes land in the order they were made.
    private let writer = DispatchQueue(label: "suggest-less", qos: .utility)

    init(fake: Bool, file: URL? = nil, defaults: UserDefaults = .standard) {
        self.file = fake ? nil : (file ?? SuggestLessStore.defaultURL())
        self.defaults = defaults
        // A damaged file is read as an empty list.
        if let file = self.file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(SuggestLess.self, from: data) {
            list = saved
        }
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("suggest-less.json")
    }

    func level(of track: Track) -> SuggestLevel? {
        list.entries.isEmpty ? nil : list.level(for: SuggestLess.key(for: track))
    }

    // The songs that may be suggested today.
    func allowed(_ tracks: [Track]) -> [Track] {
        list.allowed(tracks, day: SuggestLess.day())
    }

    // What each mix showed last time, so its songs are not worked through again on every draw.
    private struct Kept {
        let version: Int
        let day: Int
        let songsID: UUID
        let keys: [String]
        let tracks: [Track]
    }
    private var kept: [String: Kept] = [:]

    // `allowed` for one mix, worked out again only when the list, the day, the library or the mix changes.
    // `songs` gives the mix's songs; it is only asked then.
    func allowed(mix id: String, keys: [String], songsID: UUID, songs: () -> [Track]) -> [Track] {
        let day = SuggestLess.day()
        if let old = kept[id], old.version == version, old.day == day, old.songsID == songsID, old.keys == keys {
            return old.tracks
        }
        let tracks = allowed(songs())
        kept[id] = Kept(version: version, day: day, songsID: songsID, keys: keys, tracks: tracks)
        return tracks
    }

    // From a song's menu: change the level (nil puts it back) and offer Undo.
    func choose(_ level: SuggestLevel?, for track: Track) {
        let key = SuggestLess.key(for: track)
        let before = list.entry(for: key)
        if let level = level {
            list.set(key: key, title: track.title, artist: track.shownArtist, level: level,
                     added: Int(Date().timeIntervalSince1970))
        } else {
            list.clear(key)
        }
        changed()
        let message = level == nil ? "Suggesting again" : level == .less ? "Suggesting less" : "Never suggesting"
        UndoCenter.shared.offer(message) { [weak self] in self?.putBack(key, before) }
    }

    // From the list in Settings: back to as usual, with Undo.
    func remove(_ entry: SuggestEntry) {
        list.clear(entry.key)
        changed()
        UndoCenter.shared.offer("Suggesting again") { [weak self] in self?.putBack(entry.key, entry) }
    }

    private func putBack(_ key: String, _ entry: SuggestEntry?) {
        if let entry = entry { list.restore(entry) } else { list.clear(key) }
        changed()
    }

    // After a settings restore: take the list the backup brought.
    func reloadFromDefaults() {
        guard file != nil, let data = defaults.data(forKey: Self.backupKey),
              let saved = try? JSONDecoder().decode(SuggestLess.self, from: data), saved != list else { return }
        list = saved
        changed()
    }

    private func changed() {
        version += 1
        guard let file = file else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(list) else { return }
        defaults.set(data, forKey: Self.backupKey)
        writer.async { try? data.write(to: file, options: .atomic) }
    }

    // Waits for the writes made so far (for tests).
    func flush() {
        writer.sync {}
    }
}

// "Suggest less" / "Never suggest" / "Suggest again" for a song's long-press menu.
struct SuggestMenuItems: View {
    @ObservedObject private var store = SuggestLessStore.shared
    let track: Track

    var body: some View {
        let level = store.level(of: track)
        if level == nil {
            Button(action: { store.choose(.less, for: track) }) {
                Label("Suggest less", systemImage: "hand.thumbsdown")
            }
        } else {
            Button(action: { store.choose(nil, for: track) }) {
                Label("Suggest again", systemImage: "arrow.uturn.backward")
            }
        }
        if level != .never {
            Button(action: { store.choose(.never, for: track) }) {
                Label("Never suggest", systemImage: "nosign")
            }
        }
    }
}
