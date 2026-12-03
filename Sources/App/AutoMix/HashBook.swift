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
    // Songs being asked about right now (one ask per song at a time), and songs the server said
    // it does not know (not asked again in this app run). Both are guarded by `lock`.
    private var asking: [String: Task<String?, Never>] = [:]
    private var unknownToServer = Set<String>()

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

    // The song's hash, in this order:
    //  1. the remembered one;
    //  2. worked out from `file`, only when it is the cached Original (never a transcode);
    //  3. the server's answer, when `server` is given: it finds the song's Plex file path and
    //     asks the server for the hash. The answer is remembered.
    // Nil means "unknown" (no original, and the server does not know it or could not be asked).
    func hash(identity: String, file: URL, isOriginal: Bool, server: ServerHashLookup? = nil) async -> String? {
        if let saved = known(for: identity) { return saved }
        if isOriginal {
            let worked: String? = await Task.detached(priority: .utility) {
                return try? ContentHash.ofFile(at: file)
            }.value
            if let found = worked, !found.isEmpty {
                remember(found, for: identity)
                return found
            }
        }
        guard let server = server else { return nil }
        return await askServer(identity: identity, server: server)
    }

    // One ask per song at a time: a second caller waits for the first one's answer.
    private func askServer(identity: String, server: ServerHashLookup) async -> String? {
        let task: Task<String?, Never>
        lock.lock()
        if unknownToServer.contains(identity) {
            lock.unlock()
            return nil
        }
        if let running = asking[identity] {
            task = running
        } else {
            task = Task.detached(priority: .utility) { [self] in
                var answer: String? = nil
                if let path = await server.path(), !path.isEmpty {
                    switch await server.ask(path) {
                    case .found(let hash):
                        remember(hash, for: identity)
                        answer = hash
                    case .unknown:
                        markUnknown(identity)
                    case .failed:
                        break   // the network or server had a problem: try again next time
                    }
                }
                finishAsking(identity)
                return answer
            }
            asking[identity] = task
        }
        lock.unlock()
        return await task.value
    }

    private func markUnknown(_ identity: String) {
        lock.lock()
        defer { lock.unlock() }
        unknownToServer.insert(identity)
    }

    private func finishAsking(_ identity: String) {
        lock.lock()
        defer { lock.unlock() }
        asking[identity] = nil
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

// What the server said about one song's file path.
enum ServerHashAnswer: Equatable {
    case found(String)   // the server's hash
    case unknown         // the server does not have the song (or this account may not ask)
    case failed          // no answer (network, server error): worth trying again later
}

// How to ask the server for a song's hash instead of working it out from a file.
struct ServerHashLookup: Sendable {
    // The song's Plex file path, or nil when it cannot be found.
    let path: @Sendable () async -> String?
    // Asks the server about that path.
    let ask: @Sendable (String) async -> ServerHashAnswer
}
