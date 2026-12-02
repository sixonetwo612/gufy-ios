import Foundation

// Remembers which ContentHash (the server's name for a song) belongs to which song file.
//
// A hash is only ever worked out from a cached ORIGINAL file (the Wi-Fi download), because a
// transcode is not the file the server has. Once worked out it is remembered, so a later play
// (even on mobile data, when only a transcode is cached) still knows the song's name.
// The book is a small JSON file in Application Support, read the first time it is needed.
// It holds only hashes and cache names, never a song title or an address.
final class HashBook: @unchecked Sendable {
    private let file: URL
    private let lock = NSLock()
    private var loaded = false
    private var entries: [String: String] = [:]

    init(file: URL = HashBook.defaultFile()) {
        self.file = file
    }

    static func defaultFile() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("automix-hashes.json")
    }

    // What is remembered for this song, or nil.
    func known(for identity: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return entries[identity]
    }

    func remember(_ hash: String, for identity: String) {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        guard entries[identity] != hash else { return }
        entries[identity] = hash
        save()
    }

    // The song's hash: the remembered one, else (only when `file` is the cached Original)
    // worked out from the file off the main thread. Nil means "no original to hash".
    func hash(identity: String, file: URL, isOriginal: Bool) async -> String? {
        if let saved = known(for: identity) { return saved }
        guard isOriginal else { return nil }
        let worked: String? = await Task.detached(priority: .utility) {
            return try? ContentHash.ofFile(at: file)
        }.value
        guard let found = worked, !found.isEmpty else { return nil }
        remember(found, for: identity)
        return found
    }

    // MARK: the file (call these only while holding the lock)

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([String: String].self, from: data) {
            entries = saved
        }
    }

    private func save() {
        // Keeps the file small: a few thousand songs at most.
        if entries.count > 5000 {
            for key in entries.keys.prefix(entries.count - 5000) { entries[key] = nil }
        }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
