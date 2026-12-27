import SwiftUI

// Smart playlists and playlist folders (rules: Core/SmartPlaylist.swift, Core/PlaylistFolders.swift).
// Saved as JSON in Application Support/smart-playlists.json, written off the main thread. A copy goes into
// UserDefaults so the settings backup carries it. With -FakePlex nothing is written (memory only).
@MainActor
final class SmartPlaylistStore: ObservableObject {
    static let shared = SmartPlaylistStore(fake: ProcessInfo.processInfo.arguments.contains("-FakePlex"))
    static let backupKey = "smart.playlists.v1"

    @Published private(set) var library = SmartLibrary()

    private let file: URL?
    private let defaults: UserDefaults
    // One queue, so writes land in the order they were made.
    private let writer = DispatchQueue(label: "smart-playlists", qos: .utility)

    init(fake: Bool, file: URL? = nil, defaults: UserDefaults = .standard) {
        self.file = fake ? nil : (file ?? SmartPlaylistStore.defaultURL())
        self.defaults = defaults
        // A damaged file is read as an empty list.
        if let file = self.file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(SmartLibrary.self, from: data) {
            library = saved
        }
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("smart-playlists.json")
    }

    // Every change goes through here, so it is saved.
    func change(_ work: (inout SmartLibrary) -> Void) {
        var next = library
        work(&next)
        guard next != library else { return }
        library = next
        guard let file = file else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(next) else { return }
        defaults.set(data, forKey: Self.backupKey)
        writer.async { try? data.write(to: file, options: .atomic) }
    }

    // After a settings restore: take what the backup brought.
    func reloadFromDefaults() {
        guard file != nil, let data = defaults.data(forKey: Self.backupKey),
              let saved = try? JSONDecoder().decode(SmartLibrary.self, from: data) else { return }
        change { $0 = saved }
    }

    // Waits for the writes made so far (for tests).
    func flush() {
        writer.sync {}
    }
}
