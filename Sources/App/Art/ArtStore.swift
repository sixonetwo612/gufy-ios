import Foundation
import CryptoKit

// Keeps the owner's art: the manifest (with its ETag) and the downloaded files (blobs).
// Rules (ART.md): art never blocks playback. No file or network work on the main thread,
// and every call answers nil instead of failing. Every file is named by its SHA-256 and checked
// again here after it is downloaded.
// Battery rules: no timers. The manifest is asked for at start-up, after sign-in, and when the app
// comes to the foreground if the last good answer is over an hour old.
@MainActor
final class ArtStore: ObservableObject, ArtFileSource {
    static let shared = ArtStore()

    /// The art the server has, nil when there is none (yet).
    @Published private(set) var manifest: ArtManifest? { didSet { revision += 1 } }
    /// Goes up each time the manifest is replaced: what a screen worked out from the art is still right while it is the same.
    private(set) var revision = 0

    private var client: GufyServerClient?
    private var isSignedIn: () -> Bool
    private var network: () -> NetworkState
    private let supportFolder: URL   // saved manifest and ETag
    private let cacheFolder: URL     // downloaded files
    private let defaults: UserDefaults
    private let now: () -> Date
    private let cacheLimit: Int64
    private let fake: Bool

    private var etag: String?
    private var lastCheck: Date?
    private var refreshing = false
    private var loadTask: Task<Void, Never>?
    private var downloads: [String: Task<URL?, Never>] = [:]

    static let recheckInterval: TimeInterval = 3600

    init(client: GufyServerClient? = nil,
         isSignedIn: @escaping () -> Bool = { false },
         network: @escaping () -> NetworkState = { NetworkState() },
         supportFolder: URL? = nil,
         cacheFolder: URL? = nil,
         defaults: UserDefaults = .standard,
         now: @escaping () -> Date = { Date() },
         cacheLimit: Int64 = ArtSettings.cacheLimitBytes,
         fake: Bool = ProcessInfo.processInfo.arguments.contains(ArtSettings.fakeArgument)) {
        self.client = client
        self.isSignedIn = isSignedIn
        self.network = network
        self.supportFolder = supportFolder ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("art", isDirectory: true)
        self.cacheFolder = cacheFolder ?? FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("art", isDirectory: true)
        self.defaults = defaults
        self.now = now
        self.cacheLimit = cacheLimit
        self.fake = fake
        let file = manifestFile, tagFile = etagFile
        loadTask = Task { [weak self] in
            let loaded = await Task.detached(priority: .utility) { () -> (ArtManifest, String?)? in
                guard let data = try? Data(contentsOf: file),
                      let saved = try? JSONDecoder().decode(ArtManifest.self, from: data),
                      saved.version == ArtManifest.supportedVersion else { return nil }
                let tag = (try? String(contentsOf: tagFile, encoding: .utf8)).flatMap { $0.isEmpty ? nil : $0 }
                return (saved, tag)
            }.value
            guard let self, let loaded else { return }
            // A fixture or a fresh answer that came first wins.
            if self.manifest == nil {
                self.manifest = loaded.0
                self.etag = loaded.1
            }
        }
    }

    /// The app tells the store how to reach the server. Not called in the demo.
    func configure(client: GufyServerClient, isSignedIn: @escaping () -> Bool, network: @escaping () -> NetworkState) {
        self.client = client
        self.isSignedIn = isSignedIn
        self.network = network
    }

    /// Waits until the saved manifest has been read (for tests).
    func loaded() async { await loadTask?.value }

    // MARK: settings and rules

    private var artOn: Bool {
        defaults.object(forKey: ArtSettings.enabledKey) as? Bool ?? ArtSettings.enabledDefault
    }
    private var cellularOn: Bool {
        defaults.object(forKey: ArtSettings.cellularKey) as? Bool ?? ArtSettings.cellularDefault
    }

    /// May this kind of file be downloaded now? Stills: any network that is online.
    /// Videos: Wi-Fi that is not a hotspot and not Low Data Mode, or the cellular setting.
    nonisolated static func mayDownload(kind: ArtAsset.Kind, network: NetworkState,
                                        cellularSetting: Bool, artEnabled: Bool) -> Bool {
        guard artEnabled, network.isOnline else { return false }
        if kind != .mp4 { return true }
        if cellularSetting { return true }
        return network.onWiFi && !network.isExpensive && !network.isConstrained
    }

    var videoAllowed: Bool { artOn }

    // MARK: the manifest

    func album(album: String, artist: String) -> ArtAlbum? {
        guard artOn else { return nil }
        return manifest?.entry(album: album, artist: artist)
    }

    /// Call at start-up, after sign-in and on coming to the foreground. Does nothing unless signed in
    /// and the last good answer is over an hour old.
    func refreshIfDue() {
        if let last = lastCheck, now().timeIntervalSince(last) < ArtStore.recheckInterval { return }
        Task { [weak self] in await self?.refresh() }
    }

    /// Asks the server for the manifest. Any problem keeps what we have.
    func refresh() async {
        if fake { return }
        await loadTask?.value
        guard let client, isSignedIn(), !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let answer = try await client.artManifest(etag: etag)
            switch answer.status {
            case 200:
                guard let fresh = try? JSONDecoder().decode(ArtManifest.self, from: answer.data),
                      fresh.version == ArtManifest.supportedVersion else {
                    Log.shared.write("art: manifest not usable, kept the old one")
                    return
                }
                etag = answer.etag
                manifest = fresh
                let (file, tagFile, folder, tag) = (manifestFile, etagFile, supportFolder, answer.etag)
                let data = answer.data
                await Task.detached(priority: .utility) {
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try? data.write(to: file, options: .atomic)
                    if let tag { try? Data(tag.utf8).write(to: tagFile, options: .atomic) }
                    else { try? FileManager.default.removeItem(at: tagFile) }
                }.value
                Log.shared.write("art: \(fresh.albums.count) albums")
            case 404:
                manifest = nil
                etag = nil
                let (file, tagFile) = (manifestFile, etagFile)
                await Task.detached(priority: .utility) {
                    try? FileManager.default.removeItem(at: file)
                    try? FileManager.default.removeItem(at: tagFile)
                }.value
                Log.shared.write("art: none on the server")
            default:
                Log.shared.write("art: not modified")   // 304
            }
            lastCheck = now()
        } catch {
            Log.shared.write("art: manifest failed")
        }
    }

    // MARK: the files

    func cachedFile(sha256: String, type: ArtAsset.Kind) -> URL? {
        guard let url = blobURL(sha256, type),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func file(sha256: String, type: ArtAsset.Kind) async -> URL? {
        guard artOn, let target = blobURL(sha256, type) else { return nil }
        let name = target.lastPathComponent
        // Already on disk: use it and mark it as just used.
        let hit = await Task.detached(priority: .utility) { () -> Bool in
            guard FileManager.default.fileExists(atPath: target.path) else { return false }
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
            return true
        }.value
        if hit { return target }
        guard !fake, let client, isSignedIn(),
              ArtStore.mayDownload(kind: type, network: network(), cellularSetting: cellularOn, artEnabled: true)
        else { return nil }
        // Someone is already fetching this file: share that download.
        if let running = downloads[name] { return await running.value }
        let folder = cacheFolder, limit = cacheLimit, hash = sha256.lowercased()
        let task = Task.detached(priority: .utility) { () -> URL? in
            let temp = folder.appendingPathComponent(UUID().uuidString + ".tmp")
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await client.downloadArtBlob(sha256: hash, to: temp)
                guard ArtStore.sha256Hex(ofFile: temp) == hash else {
                    try? FileManager.default.removeItem(at: temp)
                    return nil
                }
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: temp, to: target)
                ArtStore.evict(folder: folder, limit: limit, keeping: name)
                return target
            } catch {
                try? FileManager.default.removeItem(at: temp)
                return nil
            }
        }
        downloads[name] = task
        let result = await task.value
        downloads[name] = nil
        return result
    }

    // MARK: fixture (fake mode and tests)

    /// Sets the manifest and copies the given files (keyed by sha256) into the cache. No network, no hash check.
    func installFixture(manifest: ArtManifest, files: [String: URL]) {
        var names: [String: String] = [:]
        for a in manifest.albums {
            for asset in a.allAssets {
                names[asset.sha256] = asset.fileName
                if let p = asset.poster { names[p] = "\(p).png" }
            }
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        for (sha, source) in files {
            guard let name = names[sha.lowercased()] else { continue }
            let target = cacheFolder.appendingPathComponent(name)
            try? fm.removeItem(at: target)
            try? fm.copyItem(at: source, to: target)
        }
        self.manifest = manifest
    }

    // MARK: clearing

    /// Deletes the downloaded files and the saved manifest. The manifest is asked for again at the next refresh.
    func clearAll() async {
        for task in downloads.values { task.cancel() }
        downloads = [:]
        manifest = nil
        etag = nil
        lastCheck = nil
        let (cache, support) = (cacheFolder, supportFolder)
        await Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: cache)
            try? FileManager.default.removeItem(at: support)
        }.value
    }

    // MARK: helpers

    private var manifestFile: URL { supportFolder.appendingPathComponent("manifest.json") }
    private var etagFile: URL { supportFolder.appendingPathComponent("manifest.etag") }

    // The cache path for a blob; nil if the name is not a real SHA-256 (so a bad name can never leave the folder).
    private func blobURL(_ sha256: String, _ type: ArtAsset.Kind) -> URL? {
        let sha = sha256.lowercased()
        guard sha.count == 64, sha.allSatisfy({ $0.isHexDigit }) else { return nil }
        return cacheFolder.appendingPathComponent("\(sha).\(type.rawValue)")
    }

    /// SHA-256 of a file, read in pieces so a video is never held in memory.
    nonisolated static func sha256Hex(ofFile url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Removes the least recently used files until the folder is within `limit`. Never `keeping`.
    nonisolated static func evict(folder: URL, limit: Int64, keeping: String) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        var files: [(url: URL, date: Date, size: Int64)] = []
        for url in items where url.pathExtension != "tmp" {
            let v = try? url.resourceValues(forKeys: Set(keys))
            files.append((url, v?.contentModificationDate ?? .distantPast, Int64(v?.fileSize ?? 0)))
        }
        var total = files.reduce(Int64(0)) { $0 + $1.size }
        for f in files.sorted(by: { $0.date < $1.date }) {
            if total <= limit { break }
            if f.url.lastPathComponent == keeping { continue }
            if (try? fm.removeItem(at: f.url)) != nil { total -= f.size }
        }
    }
}
