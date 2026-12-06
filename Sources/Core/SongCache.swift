import Foundation

// Whole songs on disk (in Caches, so iOS may clear them when space runs low).
// A song is downloaded in one burst and then played from the file, so the phone's
// radio can sleep for the rest of the song. When the folder grows past the size limit,
// the oldest files go first (never the ones that are playing or coming up next).
final class SongCache: @unchecked Sendable {
    static let defaultLimit: Int64 = 1_000_000_000   // about 1 GB

    private let folder: URL
    private let session: URLSession
    private var storedLimit: Int64
    private let lock = NSLock()
    private var inFlight: [String: SongDownload] = [:]

    // `session` is swapped for a stubbed one in tests.
    init(folder: URL, session: URLSession = .shared, limit: Int64 = SongCache.defaultLimit) {
        self.folder = folder
        self.session = session
        self.storedLimit = limit
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // The size limit in bytes. "Songs kept ready" changes it (1 GB, or 2 GB for 25 songs).
    var limit: Int64 {
        get { withLock { storedLimit } }
        set { withLock { storedLimit = newValue } }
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

    // Starts downloading the song (one request, written to disk as it arrives) and returns
    // the running download. A song already being downloaded is not asked for twice.
    // Nil when the song is already completely on disk.
    func startDownload(_ source: PlaybackSource) -> SongDownload? {
        if existingFile(for: source) != nil { return nil }
        let download: SongDownload = withLock {
            if let running = inFlight[source.cacheKey] { return running }
            let fresh = SongDownload(source: source, finalFile: fileURL(for: source))
            inFlight[source.cacheKey] = fresh
            return fresh
        }
        // Set up outside the lock; starting twice does nothing.
        download.onFinish = { [weak self] in
            self?.withLock { self?.inFlight[source.cacheKey] = nil }
        }
        download.start(session: session)
        return download
    }

    // Downloads the whole song and returns its file. A song that is already here, or
    // already being downloaded, is not asked for twice.
    func fetch(_ source: PlaybackSource) async throws -> URL {
        guard let download = startDownload(source) else { return fileURL(for: source) }
        return try await download.waitForFile()
    }

    // Deletes one song's file (used to download it again when it turns out to be broken).
    func removeFile(for source: PlaybackSource) {
        try? FileManager.default.removeItem(at: fileURL(for: source))
    }

    // Stops downloads of songs that nobody needs any more (the user skipped far ahead).
    func cancelDownloads(keeping keys: Set<String>) {
        let unwanted: [SongDownload] = withLock {
            inFlight.filter { !keys.contains($0.key) }.map { $0.value }
        }
        for download in unwanted { download.cancel() }
    }

    // Deletes the oldest files until the folder fits the limit. Files whose cache keys
    // are in `protecting` stay whatever their age. Returns the folder's size in bytes afterwards.
    @discardableResult
    func trim(protecting keys: Set<String>) -> Int64 {
        let manager = FileManager.default
        let wanted: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: wanted) else { return 0 }
        var entries: [(url: URL, date: Date, size: Int64)] = files.map { url in
            let values = try? url.resourceValues(forKeys: Set(wanted))
            return (url, values?.contentModificationDate ?? .distantPast, Int64(values?.fileSize ?? 0))
        }
        var total = entries.reduce(Int64(0)) { $0 + $1.size }
        let limit = self.limit
        entries.sort { $0.date < $1.date }
        for entry in entries where total > limit {
            if keys.contains(entry.url.deletingPathExtension().lastPathComponent) { continue }
            try? manager.removeItem(at: entry.url)
            total -= entry.size
        }
        return total
    }

    // Deletes every song file except those whose cache keys are in `keys` (the playing song and the next ready one)
    // and files still being written. Returns how many files went.
    @discardableResult
    func clear(protecting keys: Set<String>) -> Int {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return 0 }
        let busy: Set<String> = withLock { Set(inFlight.keys) }
        var removed = 0
        for url in files {
            let name = url.deletingPathExtension().lastPathComponent
            if url.pathExtension == "part" { continue }
            if keys.contains(name) || busy.contains(name) { continue }
            if (try? manager.removeItem(at: url)) != nil { removed += 1 }
        }
        return removed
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

// One song being downloaded in one request. The bytes are written to a ".part" file as they
// arrive, so playback can start from the first chunk; when the last byte is in, the file is
// renamed to its final name. Everything here is safe to call from any thread.
final class SongDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    // What has happened so far (a copy, so the caller never touches the live state).
    struct Progress {
        var bytes: Int64          // bytes on disk now
        var total: Int64?         // full size, once the server has said (nil: not known yet)
        var finished: Bool        // all bytes are in (or the download failed)
        var error: Error?
        var file: URL             // where the bytes are right now (".part" file, then the final file)
    }

    let source: PlaybackSource
    private let partFile: URL
    private let finalFile: URL
    private let lock = NSLock()
    private var handle: FileHandle?
    private var task: URLSessionDataTask?
    private var started = false
    private var written: Int64 = 0
    private var total: Int64?
    private var done = false
    private var failure: Error?
    private var waiters: [CheckedContinuation<URL, Error>] = []
    private var progressListener: (() -> Void)?
    private var finishListener: (() -> Void)?

    init(source: PlaybackSource, finalFile: URL) {
        self.source = source
        self.finalFile = finalFile
        self.partFile = finalFile.appendingPathExtension("part")
    }

    // Called (on some background thread) whenever bytes arrive or the download ends.
    var onProgress: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return progressListener }
        set { lock.lock(); progressListener = newValue; lock.unlock() }
    }

    // Called once, when the download has ended (finished, failed or cancelled).
    var onFinish: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return finishListener }
        set { lock.lock(); finishListener = newValue; lock.unlock() }
    }

    func progress() -> Progress {
        lock.lock()
        defer { lock.unlock() }
        return Progress(bytes: written, total: total, finished: done, error: failure,
                        file: done && failure == nil ? finalFile : partFile)
    }

    func start(session: URLSession) {
        lock.lock()
        if started { lock.unlock(); return }
        started = true
        lock.unlock()

        let manager = FileManager.default
        try? manager.createDirectory(at: finalFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? manager.removeItem(at: partFile)
        guard manager.createFile(atPath: partFile.path, contents: nil),
              let opened = try? FileHandle(forWritingTo: partFile) else {
            finish(error: PlexError("could not create the song file"))
            return
        }
        let created = session.dataTask(with: source.request)
        created.delegate = self
        lock.lock()
        handle = opened
        task = created
        lock.unlock()
        created.resume()
    }

    // Stops the download (nobody needs this song any more).
    func cancel() {
        lock.lock()
        let running = task
        lock.unlock()
        running?.cancel()
        if running == nil { finish(error: URLError(.cancelled)) }
    }

    // Waits until the whole song is on disk and returns its final file.
    func waitForFile() async throws -> URL {
        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if done {
                let error = failure
                lock.unlock()
                if let error = error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: finalFile) }
                return
            }
            waiters.append(continuation)
            lock.unlock()
        }
    }

    // MARK: URLSession callbacks

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            finish(error: PlexError("song answered \(http.statusCode)", status: http.statusCode))
            completionHandler(.cancel)
            return
        }
        // The size is known when the server sends it (a transcode does not).
        if response.expectedContentLength > 0 {
            lock.lock()
            total = response.expectedContentLength
            lock.unlock()
        }
        notifyProgress()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let file = handle
        lock.unlock()
        do {
            try file?.write(contentsOf: data)
        } catch {
            finish(error: error)
            dataTask.cancel()
            return
        }
        lock.lock()
        written += Int64(data.count)
        lock.unlock()
        notifyProgress()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(error: error)
    }

    // MARK: ending

    private func notifyProgress() {
        let listener = onProgress
        listener?()
    }

    // Ends the download once: renames the file when all bytes arrived, else deletes it.
    private func finish(error: Error?) {
        lock.lock()
        if done { lock.unlock(); return }
        var problem = error
        if problem == nil, let expected = total, written != expected {
            problem = URLError(.networkConnectionLost)      // the song stopped short
        }
        try? handle?.close()
        handle = nil
        let manager = FileManager.default
        if problem == nil {
            try? manager.removeItem(at: finalFile)
            do { try manager.moveItem(at: partFile, to: finalFile) } catch { problem = error }
        }
        if problem != nil { try? manager.removeItem(at: partFile) }
        if problem == nil { total = written }
        failure = problem
        done = true
        let waiting = waiters
        waiters = []
        let progressCall = progressListener
        let finishCall = finishListener
        lock.unlock()

        for waiter in waiting {
            if let problem = problem { waiter.resume(throwing: problem) }
            else { waiter.resume(returning: finalFile) }
        }
        progressCall?()
        finishCall?()
    }
}
