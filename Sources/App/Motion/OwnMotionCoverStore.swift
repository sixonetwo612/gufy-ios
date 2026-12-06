import Foundation

// Keeps the list of the user's OWN moving covers (from their Gufy server) and the videos that
// were downloaded for them.
//
// Battery rules: no timers, no polling.
// - The list is asked for when the app starts or comes to the foreground, and at most once every
//   6 hours (the server answers "not modified" cheaply when nothing changed).
// - A video is downloaded only when a cover is about to be shown, only on Wi-Fi (same rule as the
//   Apple covers), and never twice at the same time.
// The log never contains ids, names or addresses: only counts and outcomes.
@MainActor
final class OwnMotionCoverStore {
    static let shared = OwnMotionCoverStore()

    private var client: GufyServerClient?
    private var isSignedIn: () -> Bool = { false }
    private let folder: URL
    private let now: () -> Date

    private(set) var index = OwnMotionIndex(version: 1, covers: [])
    private var lastFetch: Date?
    private var etag: String?
    private var refreshing = false
    private var downloads: [String: Task<URL?, Never>] = [:]

    private struct Meta: Codable {
        var lastFetch: Date?
        var etag: String?
    }

    init(folder: URL? = nil, now: @escaping () -> Date = { Date() }) {
        self.folder = folder ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OwnMotion", isDirectory: true)
        self.now = now
        loadFromDisk()
    }

    // The app tells the store how to reach the server. Not called in the demo (no store, no network).
    func configure(client: GufyServerClient, isSignedIn: @escaping () -> Bool) {
        self.client = client
        self.isSignedIn = isSignedIn
    }

    // MARK: the list

    // Call at launch, when the app comes to the foreground and after signing in. Does nothing
    // unless signed in and the last answer is older than 6 hours.
    func refreshIfDue() {
        guard let client = client, isSignedIn(), !refreshing,
              OwnMotionRefresh.isDue(last: lastFetch, now: now()) else { return }
        refreshing = true
        Task { [weak self] in
            await self?.refresh(client)
        }
    }

    private func refresh(_ client: GufyServerClient) async {
        defer { refreshing = false }
        do {
            switch try await client.motionIndex(etag: etag) {
            case .notModified:
                Log.shared.write("own covers: not modified")
            case .fresh(let fresh, let newTag, let raw):
                index = fresh
                etag = newTag
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? raw.write(to: indexFile, options: .atomic)
                Log.shared.write("own covers: \(fresh.covers.count) in index")
            }
            lastFetch = now()
            saveMeta()
        } catch {
            let code = (error as? GufyError)?.status.map(String.init) ?? "offline"
            Log.shared.write("own covers: list failed \(code)")
        }
    }

    // MARK: videos

    // The own video for an album, or nil (not in the list, no such shape, or not downloaded and
    // not allowed to download now). `mayDownload` is the Wi-Fi / Low Power / heat rule, decided by
    // the caller. A video already on disk is returned whatever the network.
    func videoFile(artist: String?, album: String, tall: Bool, mayDownload: Bool) async -> URL? {
        guard let entry = index.match(artist: artist, album: album) else { return nil }
        guard tall ? entry.tall : entry.square else { return nil }
        let name = "\(entry.id)-\(tall ? "tall" : "square").mp4"
        let target = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: target.path) { return target }
        guard mayDownload, let client = client, isSignedIn() else { return nil }
        // Someone is already downloading this very file: wait for that one.
        if let running = downloads[name] { return await running.value }
        let task = Task { [folder] () -> URL? in
            let temp = folder.appendingPathComponent(UUID().uuidString + ".tmp")
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await client.downloadMotionVideo(id: entry.id, tall: tall, to: temp)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: temp, to: target)
                Log.shared.write("own cover download ok")
                return target
            } catch {
                try? FileManager.default.removeItem(at: temp)
                let code = (error as? GufyError)?.status.map(String.init) ?? "offline"
                Log.shared.write("own cover download failed: \(code)")
                return nil
            }
        }
        downloads[name] = task
        let result = await task.value
        downloads[name] = nil
        return result
    }

    // The same rule the Apple covers use for a new download (Wi-Fi, not a hotspot, not Low Data
    // Mode, and not in Low Power Mode or too hot).
    static func mayDownload(network: NetworkState) -> Bool {
        return MotionRules.mayFetch(MotionCoverCenter.shared.conditions, network: network)
    }

    // MARK: clearing

    // Deletes the downloaded videos and the saved list; the list is asked for again at the next refresh.
    // The file work runs off the main thread.
    func clearAll() async {
        for task in downloads.values { task.cancel() }
        downloads = [:]
        index = OwnMotionIndex(version: 1, covers: [])
        lastFetch = nil
        etag = nil
        let folder = self.folder
        await Task.detached(priority: .utility) {
            StorageReport.empty(folder: folder)
        }.value
    }

    // MARK: saved state

    private var indexFile: URL { folder.appendingPathComponent("index.json") }
    private var metaFile: URL { folder.appendingPathComponent("meta.json") }

    private func loadFromDisk() {
        if let data = try? Data(contentsOf: indexFile),
           let saved = try? JSONDecoder().decode(OwnMotionIndex.self, from: data) {
            index = saved
        }
        if let data = try? Data(contentsOf: metaFile),
           let meta = try? JSONDecoder().decode(Meta.self, from: data) {
            lastFetch = meta.lastFetch
            etag = meta.etag
        }
    }

    private func saveMeta() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Meta(lastFetch: lastFetch, etag: etag)) {
            try? data.write(to: metaFile, options: .atomic)
        }
    }
}
