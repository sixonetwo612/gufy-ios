import Foundation
import Network

// Batch 5b: sends the phone's library list to the Gufy server (PUT /api/library/songs) when it changed, so the server can find lyrics
// for every song and a party's guests can search the host's library.
//
// Rules: only while signed in to the Gufy server (the client fails when signed out); never in -FakePlex/-FakeParty runs; the list and its
// fingerprint are worked out off the main thread; the last sent fingerprint is kept in UserDefaults `library.sentFingerprint.<scope>` (one per server + account; an empty
// server count sends again anyway); at most one upload at a time (a call made meanwhile waits for the running one and shares its answer); a 404 (server too old) stops tries until the next launch. Routine sends
// (from Search) only on Wi-Fi without Low Data Mode; `force` (a party starting) sends on any network.
// Logs hold counts and timings only.
@MainActor
final class LibraryUploader {
    static let shared = LibraryUploader()
    static let fingerprintKey = "library.sentFingerprint"

    // The UserDefaults key for one server + account.
    static func fingerprintKey(scope: String) -> String { "\(fingerprintKey).\(scope)" }

    private let defaults: UserDefaults
    private let isFake: Bool
    private let network: () async -> NetworkState
    private var running: Task<Bool, Never>?   // the upload under way, if any
    private var stopped = false   // the server answered 404: no more tries until the next launch

    // Tests pass their own defaults, network and fake flag.
    init(defaults: UserDefaults = .standard, isFake: Bool? = nil,
         network: @escaping () async -> NetworkState = { await LibraryUploader.currentNetwork() }) {
        self.defaults = defaults
        let args = ProcessInfo.processInfo.arguments
        self.isFake = isFake ?? (args.contains("-FakePlex") || args.contains("-FakeParty"))
        self.network = network
    }

    // True when the server has this library list (sent now, or already up to date).
    @discardableResult
    func uploadIfNeeded(tracks: [Track], client: GufyServerClient, scope: String, force: Bool = false) async -> Bool {
        guard !isFake, !stopped else { return false }
        // One upload at a time: a later caller (forced or not) waits for the running one and gets its answer.
        if let current = running { return await current.value }
        let task = Task { await self.upload(tracks: tracks, client: client, scope: scope, force: force) }
        running = task
        let result = await task.value
        running = nil
        return result
    }

    private func upload(tracks: [Track], client: GufyServerClient, scope: String, force: Bool) async -> Bool {
        if !force {
            let net = await network()
            guard net.isOnline, net.onWiFi, !net.isConstrained else { return false }
        }

        // The list and its fingerprint are worked out off the main thread.
        let started = Date()
        let (entries, fingerprint) = await Task.detached(priority: .utility) { () -> ([LibrarySongWire], String) in
            let list = LibraryCatalog.entries(from: tracks)
            return (list, LibraryCatalog.fingerprint(list))
        }.value
        guard !entries.isEmpty else { return false }

        let key = Self.fingerprintKey(scope: scope)
        do {
            if defaults.string(forKey: key) == fingerprint {
                // Same list as last time: only send again when the server lost it.
                if try await client.libraryCount() > 0 { return true }
            }
            let done = try await client.libraryUpload(entries)
            defaults.set(fingerprint, forKey: key)
            let millis = Int(Date().timeIntervalSince(started) * 1000)
            Log.shared.write("library upload songs=\(entries.count) kept=\(done.songs) skipped=\(done.skipped) ms=\(millis)")
            return true
        } catch {
            if case GufyError.server(404) = error { stopped = true }
            Log.shared.write("library upload failed status=\(Self.statusNumber(error))")
            return false
        }
    }

    private static func statusNumber(_ error: Error) -> Int {
        if case GufyError.server(let code) = error { return code }
        return 0
    }

    // The network right now: one look at the path (an event from iOS, not a timer), then the watcher is shut again.
    nonisolated static func currentNetwork() async -> NetworkState {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "xyz.gufy.upload-network")
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.take() else { return }
                monitor.cancel()
                continuation.resume(returning: NetworkState(
                    isOnline: path.status == .satisfied, isExpensive: path.isExpensive,
                    isConstrained: path.isConstrained, onWiFi: path.usesInterfaceType(.wifi)))
            }
            monitor.start(queue: queue)
        }
    }

    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func take() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if used { return false }
            used = true
            return true
        }
    }
}
