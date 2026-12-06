import Foundation

// One voice file as the cache folder sees it (for deciding what to throw away).
struct VoiceEntry: Equatable {
    let name: String
    let size: Int
    let date: Date     // last used (the file's modification date; touched on every use)
}

// The Caches/voices folder: one `<hash>.gvox` per song, about 20 MB each, oldest used removed
// once the folder is over 300 MB. The folder can be rebuilt any time (iOS may clear Caches too).
struct VoiceStore {
    static let capBytes = 300 * 1_000_000

    let folder: URL

    init(folder: URL = VoiceStore.defaultFolder()) {
        self.folder = folder
    }

    static func defaultFolder() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("voices", isDirectory: true)
    }

    // Pure: which files to delete so the total fits in `cap`. Oldest first. `keep` (the file just
    // saved or in use) is never deleted, even when it alone is over the cap.
    static func namesToEvict(_ entries: [VoiceEntry], cap: Int = VoiceStore.capBytes, keep: String? = nil) -> [String] {
        var total = entries.reduce(0) { $0 + $1.size }
        if total <= cap { return [] }
        var gone: [String] = []
        // Oldest first; equal dates: by name, so the answer never changes between runs.
        let oldestFirst = entries.sorted { $0.date != $1.date ? $0.date < $1.date : $0.name < $1.name }
        for entry in oldestFirst {
            if total <= cap { break }
            if entry.name == keep { continue }
            gone.append(entry.name)
            total -= entry.size
        }
        return gone
    }

    // Hashes are hex; anything else never becomes a file name.
    static func isSafe(_ hash: String) -> Bool {
        return !hash.isEmpty && hash.count <= 128 && hash.allSatisfy { $0.isHexDigit }
    }

    func url(for hash: String) -> URL? {
        guard VoiceStore.isSafe(hash) else { return nil }
        return folder.appendingPathComponent("\(hash).gvox")
    }

    // Deletes every cached voice file (made again the next time karaoke is used).
    func clearAll() {
        let manager = FileManager.default
        for file in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? manager.removeItem(at: file)
        }
    }

    // The cached file's bytes (and marks it as just used), or nil.
    func load(hash: String) -> Data? {
        guard let file = url(for: hash),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return data
    }

    // Keeps a downloaded voice, then removes the oldest files above the cap.
    func save(_ data: Data, hash: String) {
        guard let file = url(for: hash) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        evict(keeping: file.lastPathComponent)
    }

    func remove(hash: String) {
        if let file = url(for: hash) { try? FileManager.default.removeItem(at: file) }
    }

    func evict(keeping: String? = nil) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var entries: [VoiceEntry] = []
        for file in files where file.pathExtension == "gvox" {
            let values = try? file.resourceValues(forKeys: Set(keys))
            entries.append(VoiceEntry(name: file.lastPathComponent, size: values?.fileSize ?? 0,
                                      date: values?.contentModificationDate ?? .distantPast))
        }
        for name in VoiceStore.namesToEvict(entries, keep: keeping) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
