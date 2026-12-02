import Foundation

// Finds and downloads an album's Apple Music motion cover as ONE local .mp4 file the lock screen can play.
// It is only ever called when iOS asks for the video (nothing is fetched ahead of time).
//
// Why join the pieces ourselves instead of AVAssetDownloadURLSession: Apple's playlists use fMP4 pieces
// (an init piece plus media pieces). Putting them one after another gives a plain fragmented .mp4 that
// AVPlayerLayer plays directly, with no download session, no .movpkg bundle and no background daemon.
//
// No Apple Music sign-in or token is used: only the public store search and the public album page.
// Logs hold the kind, size, cache hit or miss and a short reason; never an address or a token.

// A failure with a short reason that is safe to log.
struct MotionFailure: Error {
    let reason: String
}

actor AppleMotionService {
    typealias Fetch = (URL) async throws -> Data

    // The one used by the app.
    static let shared = AppleMotionService(cache: MotionCache(folder: MotionCache.defaultFolder()))

    private let cache: MotionCache
    private let fetch: Fetch
    private let log: Log
    private var running: [String: Task<URL?, Never>] = [:]   // one download per album and shape at a time
    private var failedThisRun = Set<String>()                // a failed album is not retried until the app restarts

    // The most a cover's video may be, all its pieces together.
    static let largestBytes = 80 * 1024 * 1024

    init(cache: MotionCache, log: Log = Log.shared, fetch: @escaping Fetch = AppleMotionService.networkFetch) {
        self.cache = cache
        self.log = log
        self.fetch = fetch
    }

    // The local video for an album, or nil (the lock screen then keeps the still picture).
    // `side` is the smaller side, in pixels, of the size iOS asked for.
    // `logName` starts each log line ("lock art" for the lock screen, "cover motion" inside the app).
    func videoFile(albumKey: String, artist: String, album: String, kind: MotionKind, side: Int,
                   logName: String = "lock art") async -> URL? {
        let name = cache.name(albumKey: albumKey, kind: kind)
        let label = "\(logName) kind=\(kind.rawValue) size=\(side)"
        switch cache.lookup(albumKey: albumKey, kind: kind) {
        case .file(let url):
            log.write("\(label) cache=hit")
            return url
        case .noMotion:
            log.write("\(label) cache=none (no motion cover, checked recently)")
            return nil
        case .unknown:
            break
        }
        if failedThisRun.contains(name) {
            log.write("\(label) cache=miss skipped (failed earlier this run)")
            return nil
        }
        if let existing = running[name] { return await existing.value }
        log.write("\(label) cache=miss")
        let task = Task<URL?, Never> { [weak self] in
            guard let self = self else { return nil }
            return await self.download(albumKey: albumKey, artist: artist, album: album, kind: kind, side: side, name: name, label: label)
        }
        running[name] = task
        let result = await task.value
        running[name] = nil
        return result
    }

    // What the cache already knows, without any network: a file, "no motion cover", or nothing yet.
    func status(albumKey: String, kind: MotionKind) -> MotionCache.Entry {
        return cache.lookup(albumKey: albumKey, kind: kind)
    }

    private func download(albumKey: String, artist: String, album: String, kind: MotionKind,
                          side: Int, name: String, label: String) async -> URL? {
        do {
            let url = try await fetchVideo(albumKey: albumKey, artist: artist, album: album, kind: kind, side: side)
            if let url = url {
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let bytes = (attributes?[.size] as? NSNumber)?.intValue ?? 0
                log.write("\(label) result=ok bytes=\(bytes)")
            } else {
                log.write("\(label) result=none (album has no motion cover of this shape)")
            }
            return url
        } catch let failure as MotionFailure {
            failedThisRun.insert(name)
            log.write("\(label) result=failed reason=\(failure.reason)")
            return nil
        } catch {
            failedThisRun.insert(name)
            log.write("\(label) result=failed reason=other")
            return nil
        }
    }

    // Returns the stored file, or nil when the album has no cover of this shape (and remembers that).
    private func fetchVideo(albumKey: String, artist: String, album: String, kind: MotionKind, side: Int) async throws -> URL? {
        // 1. The album's page, from the store's public search.
        var search = URLComponents(string: "https://itunes.apple.com/search")!
        search.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(album)"),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "15"),
        ]
        let searchData = try await get(search.url!, step: "search")
        let pageLinks = AppleMotion.pickAlbums(searchJSON: searchData, artist: artist, album: album)
        if pageLinks.isEmpty {
            for k in MotionKind.allCases { cache.storeNone(albumKey: albumKey, kind: k) }
            return nil
        }

        // 2. Each page names the videos (one page tells us about both shapes). Read the pages in turn
        // (at most 3) until one has the wanted shape; a shape is marked "none" only if no page had it.
        var found: [MotionKind: String] = [:]
        for pageLink in pageLinks {
            let page = String(decoding: try await get(URL(string: pageLink)!, step: "page"), as: UTF8.self)
            for k in MotionKind.allCases where found[k] == nil {
                if let link = AppleMotion.videoURL(inPage: page, kind: k) { found[k] = link }
            }
            if found[kind] != nil { break }
        }
        for k in MotionKind.allCases where found[k] == nil { cache.storeNone(albumKey: albumKey, kind: k) }
        let wanted = found[kind]
        guard let masterLink = wanted else { return nil }

        // 3. The playlist of sizes, then the chosen size's list of pieces.
        let master = String(decoding: try await get(try apple(masterLink), step: "master"), as: UTF8.self)
        let offered = AppleMotion.variants(master: master, base: masterLink)
        guard let chosen = AppleMotion.choose(offered, side: side) else { throw MotionFailure(reason: "no-h264-variant") }
        let media = String(decoding: try await get(try apple(chosen.url), step: "playlist"), as: UTF8.self)
        if AppleMotion.isEncrypted(media: media) { throw MotionFailure(reason: "encrypted") }
        let pieces = AppleMotion.pieces(media: media, base: chosen.url)
        if pieces.parts.isEmpty { throw MotionFailure(reason: "no-pieces") }
        if !AppleMotion.isFragmentedMP4(pieces) { throw MotionFailure(reason: "not-fmp4") }

        // 4. Download the pieces one by one straight into a file (never all in memory), then keep it.
        let temp = cache.newTempFile()
        FileManager.default.createFile(atPath: temp.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: temp) else { throw MotionFailure(reason: "disk") }
        var written = 0
        do {
            for address in AppleMotion.downloadList(pieces) {
                let data = try await get(try apple(address), step: "piece")
                written += data.count
                if written > AppleMotionService.largestBytes { throw MotionFailure(reason: "too-big") }
                handle.write(data)
            }
            try handle.close()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        guard let stored = cache.store(movedFrom: temp, albumKey: albumKey, kind: kind) else {
            throw MotionFailure(reason: "disk")
        }
        return stored
    }

    // Only Apple's own HTTPS addresses are ever asked for.
    private func apple(_ link: String) throws -> URL {
        guard AppleMotion.isApple(link), let url = URL(string: link) else { throw MotionFailure(reason: "not-apple-address") }
        return url
    }

    private func get(_ url: URL, step: String) async throws -> Data {
        do {
            return try await fetch(url)
        } catch let failure as MotionFailure {
            throw MotionFailure(reason: "\(step)-\(failure.reason)")
        } catch let error as URLError {
            throw MotionFailure(reason: "\(step)-network-\(error.code.rawValue)")
        } catch {
            throw MotionFailure(reason: "\(step)-error")
        }
    }

    // MARK: network

    // A browser-like reader: the album page only carries the video address for a browser. Low Data Mode is honoured.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.allowsConstrainedNetworkAccess = false
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
        ]
        return URLSession(configuration: config)
    }()

    static func networkFetch(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw MotionFailure(reason: "http-\(http.statusCode)")
        }
        return data
    }
}
