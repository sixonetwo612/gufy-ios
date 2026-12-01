import Foundation

// Whole songs on disk (in Caches, so iOS may clear them when space runs low).
// A song is downloaded in one burst and then played from the file, so the phone's
// radio can sleep for the rest of the song. When the folder grows past the size limit,
// the oldest files go first (never the ones that are playing or coming up next).
final class SongCache: @unchecked Sendable {
    static let defaultLimit: Int64 = 1_000_000_000   // about 1 GB

    private let folder: URL
    private let session: URLSession
    private let limit: Int64
    private let lock = NSLock()
    private var inFlight: [String: Task<URL, Error>] = [:]

    // `session` is swapped for a stubbed one in tests.
    init(folder: URL, session: URLSession = .shared, limit: Int64 = SongCache.defaultLimit) {
        self.folder = folder
        self.session = session
        self.limit = limit
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    static func defaultFolder() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("songs", isDirectory: true)
    }

    func fileURL(for source: PlaybackSource) -> URL {
        return folder.appendingPathComponent(source.fileName)
    }

    // The cached file, if the song is already here. Using it marks it as recently used.
    func existingFile(for source: PlaybackSource) -> URL? {
        let file = fileURL(for: source)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return file
    }

    // Downloads the whole song (one request) and returns its file. A song that is
    // already here, or already being downloaded, is not asked for twice.
    func fetch(_ source: PlaybackSource) async throws -> URL {
        if let have = existingFile(for: source) { return have }
        let task: Task<URL, Error> = withLock {
            if let running = inFlight[source.cacheKey] { return running }
            let started = Task<URL, Error> { [self] in
                defer { withLock { inFlight[source.cacheKey] = nil } }
                return try await download(source)
            }
            inFlight[source.cacheKey] = started
            return started
        }
        return try await task.value
    }

    private func download(_ source: PlaybackSource) async throws -> URL {
        let (temporary, response) = try await session.download(for: source.request)
        let manager = FileManager.default
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? manager.removeItem(at: temporary)
            throw PlexError("song answered \(http.statusCode)", status: http.statusCode)
        }
        let file = fileURL(for: source)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        if manager.fileExists(atPath: file.path) { try manager.removeItem(at: file) }
        try manager.moveItem(at: temporary, to: file)
        return file
    }

    // Stops downloads of songs that nobody needs any more (the user skipped far ahead).
    func cancelDownloads(keeping keys: Set<String>) {
        let unwanted: [Task<URL, Error>] = withLock {
            inFlight.filter { !keys.contains($0.key) }.map { $0.value }
        }
        for task in unwanted { task.cancel() }
    }

    // Deletes the oldest files until the folder fits the limit. Files whose cache keys
    // are in `protecting` stay whatever their age.
    func trim(protecting keys: Set<String>) {
        let manager = FileManager.default
        let wanted: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: wanted) else { return }
        var entries: [(url: URL, date: Date, size: Int64)] = files.map { url in
            let values = try? url.resourceValues(forKeys: Set(wanted))
            return (url, values?.contentModificationDate ?? .distantPast, Int64(values?.fileSize ?? 0))
        }
        var total = entries.reduce(Int64(0)) { $0 + $1.size }
        entries.sort { $0.date < $1.date }
        for entry in entries where total > limit {
            if keys.contains(entry.url.deletingPathExtension().lastPathComponent) { continue }
            try? manager.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    // Deletes everything (used when signing out).
    func clear() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
