import Foundation
import SwiftUI

// The app's state: signed in or not, which server, and the library.
@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case starting, signedOut, choosingServer, ready
    }

    @Published var phase: Phase = .starting
    @Published var index = LibraryIndex(library: MusicLibrary.empty)
    @Published var server: PlexServer?
    @Published var servers: [PlexServer] = []
    @Published var pinCode: String?
    @Published var authURL: URL?             // the Plex page to open for the waiting PIN
    @Published var pinKind: PinKind = .strong
    @Published var showCodeHint = false       // the approve page was closed without approving
    @Published var message: String?          // a status or error line for the user
    @Published var isRefreshing = false
    @Published var isLookingForServers = false

    // True with the -FakePlex launch argument: a built-in library, no network.
    let isFake: Bool
    // True with -FakeLongLyrics (UI tests only): the demo lyrics get 60 long lines, one every 1 s.
    let fakeLongLyrics: Bool
    // True with -FakeForeignLyrics (UI tests only): the demo lyrics are a few Japanese lines.
    let fakeForeignLyrics: Bool
    private let cache: LibraryCache
    // Every library save and the clean-up at sign-out go through this (in order, off the main thread).
    let saver: LibrarySaver
    // Which library may be shown: a build that finishes with an older turn than this is thrown away.
    private var newestTurn = 0
    // Goes up with every playlist change made in the app or read from Plex.
    private var playlistEdits = 0
    // Goes up at sign-out, so answers asked for before it are dropped.
    private var session = 0
    // True for a speed measurement (-FakePlex with -SpeedRun): the big saved library, see SpeedProbe.
    private let isSpeedRun: Bool
    private let client = PlexClient(clientID: AppModel.clientID())
    // Finds song lyrics (a built-in fake one with -FakePlex, so tests never use the network).
    lazy var lyrics: LyricsProviding = {
        if isFake { return FakeLyricsSource(long: fakeLongLyrics, foreign: fakeForeignLyrics) }
        return LyricsLoader(
            store: LyricsStore(folder: LyricsStore.defaultFolder()),
            plex: client,
            lrclib: LRCLibClient(session: URLSession(configuration: .ephemeral)))
    }()
    // Finds songs that sound like one song (a made-up neighbour list with -FakePlex).
    lazy var radio: PlexRadioFetching = {
        if isFake { return FakeRadio(tracks: { [unowned self] in self.index.tracks }) }
        return client
    }()
    // How AutoMix finds a song's Plex file path: the one saved with the song, else read from
    // Plex's metadata page (only called when the server must be asked for the song's hash).
    func fileFinder(for track: Track) -> (@Sendable () async -> String?)? {
        if let saved = track.file, !saved.isEmpty { return { saved } }
        guard let server = server else { return nil }
        let client = self.client
        let key = track.key
        return { try? await client.filePath(server: server, trackKey: key) }
    }
    // What the app tells Plex about listening (plays and likes).
    var plexSync: PlexSyncing { client }
    // Set by the listening model: called once when the network comes back.
    var onOnline: (() -> Void)?
    // Set by the downloads: called once each time a freshly loaded library is on screen.
    var onLibraryLoaded: (() -> Void)?
    // Wi-Fi or mobile data; the player and the server-address check both read it.
    let network = NetworkWatcher()
    private var repickTask: Task<Void, Never>?
    private var fakeSerial = 0        // hands out ids for playlists made in -FakePlex mode
    // This install's id for Plex (also used in song addresses).
    var plexClientID: String { client.clientID }
    private var signInTask: Task<Void, Never>?
    private let authSheet = PlexAuthSheet()
    private var pending: PendingPin?          // the PIN being waited on, if any
    private var pollFailuresInARow = 0
    private var timerPolls = 0
    private var pinsBlockedUntil: Date?       // plex.tv said "too many tries" (HTTP 429)
    private var pollPauseSeconds: UInt64 = 0  // extra wait before the next check after a 429
    static let tooManyTries = "Plex says too many tries. Wait a minute, then try again."

    // True with the -FakeSignIn launch argument: shows the code-waiting screen with a
    // made-up code and never touches the network (for screenshots).
    let isFakeSignIn: Bool

    convenience init() {
        self.init(arguments: ProcessInfo.processInfo.arguments)
    }

    // The real setup. Tests pass their own list (for example ["-FakePlex"]) so they do not
    // depend on how the test app was launched.
    // `cacheFolder`: where tests keep the saved library.
    init(arguments: [String], cacheFolder: URL? = nil) {
        isFake = arguments.contains("-FakePlex")
        fakeLongLyrics = arguments.contains("-FakeLongLyrics")
        fakeForeignLyrics = arguments.contains("-FakeForeignLyrics")
        isFakeSignIn = arguments.contains("-FakeSignIn")
        isSpeedRun = isFake && arguments.contains("-SpeedRun")
        cache = LibraryCache(folder: cacheFolder ?? (isSpeedRun ? SpeedProbe.folder : LibraryCache.defaultFolder()))
        saver = LibrarySaver(cache: cache)
        if isFakeSignIn {
            pinCode = "fake7k2m9q4x8w3n5r6t1y0zab"
            authURL = client.authURL(code: "fake-code")
            showCodeHint = true
            phase = .signedOut
        } else if isFake {
            if isSpeedRun {
                // Read and sorted right here, as a real launch does with its saved library.
                index = LibraryIndex(library: cache.loadLibrary() ?? .empty)
            } else {
                index = LibraryIndex(library: FakeLibrary.make(shortSongs: arguments.contains("-FakeShortSongs"),
                                                                  quietEdges: arguments.contains("-FakeQuietEdges"),
                                                                  unplayed: arguments.contains("-FakeUnplayed")))
            }
            server = FakeLibrary.server
            phase = .ready
            Log.shared.write("fake library loaded")
        } else {
            start()
            network.start { [weak self] in self?.networkChanged() }
        }
    }

    // A random id for this install, which Plex uses to tell devices apart (not a secret).
    nonisolated private static func clientID() -> String {
        let key = "plexClientID"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let made = "gufy-ios-" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(made, forKey: key)
        return made
    }

    // On launch: show the cached library at once, then refresh it in the background.
    private func start() {
        guard Keychain.get(Keychain.accountToken) != nil else {
            phase = .signedOut
            resumeSignInIfWaiting()
            return
        }
        if var saved = cache.loadServer(), let token = Keychain.get(Keychain.serverToken) {
            saved.token = token
            server = saved
            if let library = cache.loadLibrary() {
                index = LibraryIndex(library: library)
                // Later, so launch is not slowed.
                Task { [weak self] in
                    guard let self = self else { return }
                    LibraryChangeHook.libraryChanged(self.index)
                }
            }
            phase = .ready
            refresh()
        } else {
            phase = .choosingServer
            Task { await findServers() }
        }
    }

    // If iOS closed the app while the user was on Plex's page, keep waiting on that PIN.
    private func resumeSignInIfWaiting() {
        guard let saved = PendingPin.load() else { return }
        show(saved)
        Log.shared.write("sign-in: resuming the wait on a saved PIN")
        signInTask = Task { [weak self] in
            await self?.waitForApproval(saved)
        }
    }

    // MARK: sign-in
    //
    // How it works: ask plex.tv for a PIN, open Plex's page (in a sheet inside the app)
    // where the user approves it, and keep asking plex.tv whether the PIN has been
    // approved. We ask every 2 seconds, and also straight away when the sheet closes
    // and when the app comes back to the front. The PIN (never a token) is saved, so a
    // relaunch keeps waiting on it if iOS closed the app in the meantime.

    // `kind` .strong opens Plex's approve page; .code shows a short code for plex.tv/link.
    // A new PIN is only ever asked for here (a button tap), never on launch.
    func beginSignIn(kind: PinKind = .code) {
        if let until = pinsBlockedUntil, until > Date() {
            message = AppModel.tooManyTries
            Log.shared.write("sign-in: not asking for a PIN yet (plex.tv said 429 a moment ago)")
            return
        }
        signInTask?.cancel()
        message = nil
        signInTask = Task { [weak self] in
            await self?.runSignIn(kind: kind)
        }
    }

    func cancelSignIn() {
        Log.shared.write("sign-in: cancelled by the user")
        signInTask?.cancel()
        signInTask = nil
        authSheet.close()
        clearPending()
    }

    // The fallback: drop the current PIN and get a short code to type on plex.tv/link.
    func useCodeInstead() {
        Log.shared.write("sign-in: switching to a short code")
        if isFakeSignIn {
            pinKind = .code
            pinCode = "K7QD"
            authURL = PlexClient.linkURL
            showCodeHint = false
            return
        }
        authSheet.close()
        clearPending()
        beginSignIn(kind: .code)
    }

    // Opens (or reopens) the Plex page for the waiting PIN in the in-app sheet.
    func openSignInPage() {
        guard let url = authURL, let pin = pending, !isFakeSignIn else { return }
        let label = pin.kind == .code ? "plex.tv/link" : "Plex approve"
        authSheet.open(url, label: label) { [weak self] _ in
            self?.pageClosed(pin)
        }
    }

    // The sheet was closed: ask plex.tv straight away (when the user is already logged
    // in, Plex may approve the PIN by itself and then show its home page). If the
    // approve page closed without approval, point the user at the short-code way.
    private func pageClosed(_ pin: PendingPin) {
        guard pending == pin, phase == .signedOut else { return }
        Task { [weak self] in
            guard let self = self else { return }
            Log.shared.write("sign-in: checking now (Plex page closed, \(pin.kind.rawValue) PIN)")
            if await self.checkPin(pin, logWaiting: true) { return }
            guard self.pending == pin, self.phase == .signedOut, pin.kind == .strong else { return }
            self.showCodeHint = true
        }
    }

    // Called when the app comes back to the front.
    func appBecameActive() {
        checkPinNow(reason: "app back in front")
    }

    private func runSignIn(kind: PinKind) async {
        // A saved PIN that is still good is used again instead of asking for a new one.
        if let saved = PendingPin.load(), saved.kind == kind {
            show(saved)
            Log.shared.write("sign-in: using the saved \(kind.rawValue) PIN again")
            openSignInPage()
            await waitForApproval(saved)
            return
        }
        do {
            let pin = try await client.startPin(kind: kind)
            let saved = PendingPin(id: pin.id, code: pin.code, created: Date(), kind: kind)
            saved.save()
            show(saved)
            Log.shared.write("sign-in: got a \(kind.rawValue) PIN (app id ends \(client.clientID.suffix(4))), waiting for approval")
            openSignInPage()
            await waitForApproval(saved)
        } catch is CancellationError {
            return
        } catch {
            let status = (error as? PlexError)?.status.map { "HTTP \($0)" } ?? "no HTTP status"
            if (error as? PlexError)?.status == 429 {
                pinsBlockedUntil = Date().addingTimeInterval(60)
                message = AppModel.tooManyTries
            } else {
                message = "Could not start sign-in: \(error.localizedDescription)"
            }
            Log.shared.write("sign-in failed to start (\(kind.rawValue) PIN, \(status)): \(error.localizedDescription)")
            clearPending()
        }
    }

    // Shows the waiting screen for a PIN.
    private func show(_ pin: PendingPin) {
        pending = pin
        pinKind = pin.kind
        pinCode = pin.code
        authURL = pin.kind == .code ? PlexClient.linkURL : client.authURL(code: pin.code)
    }

    private func clearPending() {
        pending = nil
        PendingPin.clear()
        pinCode = nil
        authURL = nil
        pinKind = .strong
        showCodeHint = false
    }

    // Asks plex.tv every 2 seconds until the PIN is approved, runs out, or is cancelled.
    private func waitForApproval(_ pin: PendingPin) async {
        while !pin.isExpired() {
            if Task.isCancelled || pending != pin { return }
            timerPolls += 1
            // Log a "still waiting" line only every 15th check (about 30 seconds).
            if await checkPin(pin, logWaiting: timerPolls % 15 == 1) { return }
            // Normally 2 seconds; longer after plex.tv said "too many tries".
            let pause = pollPauseSeconds
            pollPauseSeconds = 0
            do {
                try await Task.sleep(nanoseconds: (2 + pause) * 1_000_000_000)
            } catch {
                return  // cancelled
            }
        }
        guard pending == pin else { return }
        Log.shared.write("sign-in: the PIN ran out before it was approved")
        message = "The sign-in code ran out. Try again."
        authSheet.close()
        clearPending()
    }

    // One question to plex.tv outside the 2-second timer.
    private func checkPinNow(reason: String) {
        guard let pin = pending, phase == .signedOut, !isFakeSignIn else { return }
        Log.shared.write("sign-in: checking now (\(reason))")
        Task { [weak self] in
            _ = await self?.checkPin(pin, logWaiting: true)
        }
    }

    // Asks once whether the PIN is approved. True when sign-in is finished (or the PIN
    // is gone). Failures are written to the log (never the token) and waiting goes on.
    private func checkPin(_ pin: PendingPin, logWaiting: Bool = false) async -> Bool {
        do {
            guard let token = try await client.pollPin(id: pin.id) else {
                pollFailuresInARow = 0
                if message == AppModel.tooManyTries { message = nil }
                if logWaiting {
                    Log.shared.write("sign-in: \(pin.kind.rawValue) PIN not approved yet (HTTP 200)")
                }
                return false
            }
            Log.shared.write("sign-in: \(pin.kind.rawValue) PIN approved (HTTP 200)")
            finishSignIn(pin: pin, token: token)
            return true
        } catch is CancellationError {
            return false
        } catch {
            pollFailuresInARow += 1
            let status = (error as? PlexError)?.status.map { "HTTP \($0)" } ?? "no HTTP status"
            Log.shared.write("sign-in: \(pin.kind.rawValue) PIN check failed (\(status), \(pollFailuresInARow) in a row): \(error.localizedDescription)")
            if (error as? PlexError)?.status == 404, pending == pin {
                // plex.tv no longer knows this PIN (it ran out or was used up).
                message = "The sign-in code is no longer valid. Try again."
                authSheet.close()
                clearPending()
                signInTask?.cancel()
                return true
            }
            if (error as? PlexError)?.status == 429 {
                pollPauseSeconds = 30
                message = AppModel.tooManyTries
                return false
            }
            if pollFailuresInARow >= 5 {
                message = "Cannot reach plex.tv right now. Still trying…"
            }
            return false
        }
    }

    // The PIN was approved: keep the token in the Keychain and move on to the servers.
    private func finishSignIn(pin: PendingPin, token: String) {
        // Two checks can answer at once; only the first one counts.
        guard pending == pin, phase == .signedOut else { return }
        Keychain.set(token, for: Keychain.accountToken)
        Log.shared.write("sign-in: approved")
        authSheet.close()
        clearPending()
        signInTask?.cancel()
        signInTask = nil
        pollFailuresInARow = 0
        message = nil
        phase = .choosingServer
        Task { await findServers() }
    }

    // MARK: servers

    func findServers() async {
        guard let token = Keychain.get(Keychain.accountToken) else {
            phase = .signedOut
            return
        }
        isLookingForServers = true
        defer { isLookingForServers = false }
        message = nil
        do {
            let found = try await client.servers(accountToken: token)
            servers = found
            Log.shared.write("servers found: \(found.count)")
            if found.count == 1 {
                choose(found[0])
            } else if found.isEmpty {
                message = "No Plex server answered. Check that it is on and try again."
            }
        } catch {
            message = "Could not list your servers: \(error.localizedDescription)"
            Log.shared.write("server list failed: \(error.localizedDescription)")
        }
    }

    // Remember the chosen server (its token goes to the Keychain), then load its library.
    func choose(_ chosen: PlexServer) {
        Keychain.set(chosen.token, for: Keychain.serverToken)
        try? cache.saveServer(chosen)
        server = chosen
        phase = .ready
        Log.shared.write("server chosen, remote=\(chosen.remote)")
        refresh()
    }

    // MARK: library

    func refresh() {
        if isFake || isRefreshing { return }
        Task { await refreshNow() }
    }

    func refreshNow() async {
        if isFake || isRefreshing { return }
        guard var current = server else { return }
        let session = self.session
        isRefreshing = true
        // (After a sign-out the flag belongs to the next account's refresh.)
        defer { if session == self.session { isRefreshing = false } }

        // Find the best address again (home Wi-Fi or away), keeping the same server.
        await repickServer()
        guard session == self.session else { return }
        current = server ?? current
        // A playlist change made from here on is newer than what Plex is about to answer.
        let edits = playlistEdits

        do {
            message = index.tracks.isEmpty ? "Loading your library…" : nil
            var listed: Set<String>?
            let library = try await client.library(server: current, progress: { [weak self] done, total in
                guard let self = self, session == self.session, self.index.tracks.isEmpty else { return }
                self.message = "Loading songs: \(done) of \(total)"
            }, listed: { listed = $0 })
            guard session == self.session else { return }
            forgetGonePlaylists(listed, server: current.machine, editsSeen: edits)
            await adopt(library, editsSeen: edits).value
            guard session == self.session else { return }
            message = nil
            Log.shared.write("library loaded: \(library.tracks.count) songs, \(library.playlists.count) playlists")
        } catch {
            guard session == self.session else { return }
            message = "Could not refresh the library: \(error.localizedDescription)"
            Log.shared.write("library refresh failed: \(error.localizedDescription)")
        }
    }

    // Shows a freshly loaded library and saves it (the speed measurement times exactly this). The sorting runs off
    // the main thread; the task ends when the library is on screen, or was dropped.
    //
    // Rules that must always hold (AppModelLibraryTests):
    // - The library handed in last wins, whichever build finishes first.
    // - A playlist change made after `editsSeen` (default: this call) is kept over the library's own playlists.
    // - After a sign-out nothing handed in before it is shown or saved.
    @discardableResult
    func adopt(_ library: MusicLibrary, editsSeen: Int? = nil) -> Task<Void, Never> {
        newestTurn += 1
        let turn = newestTurn
        let seen = editsSeen ?? playlistEdits
        return Task {
            let built = await Task.detached(priority: .userInitiated) { LibraryIndex(library: library) }.value
            guard turn == newestTurn else { return }
            index = seen == playlistEdits ? built : built.with(playlists: index.playlists)
            // Demo mode never puts its made-up music into Spotlight.
            if !isFake { LibraryChangeHook.libraryChanged(index) }
            saver.save(index.library)
            onLibraryLoaded?()
        }
    }

    // Asks plex.tv which address of the server answers best now, and switches to it.
    private func repickServer() async {
        let session = self.session
        guard !isFake, let current = server, !current.machine.isEmpty,
              let account = Keychain.get(Keychain.accountToken),
              let found = try? await client.servers(accountToken: account),
              let same = found.first(where: { $0.machine == current.machine }),
              same != current, session == self.session else { return }
        server = same
        Keychain.set(same.token, for: Keychain.serverToken)
        try? cache.saveServer(same)
        Log.shared.write("server address re-picked, remote=\(same.remote)")
    }

    // The network changed (Wi-Fi or mobile data). One check after a short settle time,
    // so the song downloads and the library use the right address (home or internet).
    func networkChanged() {
        guard !isFake, phase == .ready, network.state.isOnline else { return }
        repickTask?.cancel()
        repickTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self = self, !self.isRefreshing else { return }
            Log.shared.write("network changed, wifi=\(self.network.state.onWiFi), expensive=\(self.network.state.isExpensive)")
            await self.repickServer()
            self.onOnline?()
        }
    }

    func signOut() {
        cancelSignIn()
        Keychain.delete(Keychain.accountToken)
        Keychain.delete(Keychain.serverToken)
        // Anything still being loaded, sorted or saved for this account is dropped.
        session += 1
        newestTurn += 1
        isRefreshing = false
        saver.clear()
        index = LibraryIndex(library: MusicLibrary.empty)
        SpotlightIndexer.shared.clear()
        server = nil
        servers = []
        message = nil
        phase = .signedOut
        Log.shared.write("signed out")
    }
}

// MARK: playlist editing

// Each method does the change (on Plex, or in memory with -FakePlex), then refreshes the playlists.
// They throw a PlexError whose text is safe to show; use `PlaylistFailure.text` for the alert.
enum PlaylistFailure {
    static func text(_ error: Error) -> String {
        let detail = (error as? PlexError)?.message ?? error.localizedDescription
        return "Plex could not make that change. Check the connection and try again. (\(detail))"
    }
}

extension AppModel {
    // Makes a playlist of `tracks` (may be empty) and returns its key.
    @discardableResult
    func createPlaylist(title: String, tracks: [Track]) async throws -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if isFake {
            let key = "fp\(fakeCounter())"
            edit { PlaylistEdit.create(&$0, key: key, title: name, tracks: tracks, nextID: self.fakeItemID) }
            return key
        }
        guard let server = server else { throw PlexError("No server is chosen") }
        let key = try await client.createPlaylist(server: server, title: name, trackKeys: tracks.map { $0.key })
        await reloadPlaylists()
        return key
    }

    func addToPlaylist(key: String, tracks: [Track]) async throws {
        if isFake {
            edit { PlaylistEdit.add(&$0, key: key, tracks: tracks, nextID: self.fakeItemID) }
            return
        }
        guard let server = server else { throw PlexError("No server is chosen") }
        do {
            try await client.addToPlaylist(server: server, key: key, trackKeys: tracks.map { $0.key })
        } catch {
            await reloadPlaylists()   // some songs may have gone in before it failed
            throw error
        }
        await reloadPlaylists()
    }

    // Takes the entries at `offsets` out of the playlist.
    func removeFromPlaylist(key: String, offsets: IndexSet) async throws {
        guard let list = index.playlists.first(where: { $0.key == key }), list.isEditable else { return }
        let ids = offsets.compactMap { list.itemIDs.indices.contains($0) ? list.itemIDs[$0] : nil }
        edit { lists in ids.forEach { PlaylistEdit.remove(&lists, key: key, itemID: $0) } }
        if isFake { return }
        guard let server = server else { throw PlexError("No server is chosen") }
        do {
            for id in ids { try await client.removeFromPlaylist(server: server, key: key, itemID: id) }
        } catch {
            await reloadPlaylists()
            throw error
        }
        await reloadPlaylists()
    }

    // A drag in the playlist list: shows the new order at once, then tells Plex one entry at a time.
    func movePlaylistItems(key: String, from source: IndexSet, to destination: Int) async throws {
        guard let list = index.playlists.first(where: { $0.key == key }), list.isEditable else { return }
        let steps = PlaylistEdit.moves(ids: list.itemIDs, source: source, destination: destination)
        edit { lists in steps.forEach { PlaylistEdit.move(&lists, key: key, itemID: $0.itemID, after: $0.after) } }
        if isFake { return }
        guard let server = server else { throw PlexError("No server is chosen") }
        do {
            for step in steps {
                try await client.movePlaylistItem(server: server, key: key, itemID: step.itemID, after: step.after)
            }
        } catch {
            await reloadPlaylists()
            throw error
        }
        await reloadPlaylists()
    }

    func renamePlaylist(key: String, to title: String) async throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if isFake {
            edit { PlaylistEdit.rename(&$0, key: key, title: name) }
            return
        }
        guard let server = server else { throw PlexError("No server is chosen") }
        try await client.renamePlaylist(server: server, key: key, title: name)
        await reloadPlaylists()
    }

    func deletePlaylist(key: String) async throws {
        if isFake {
            edit { PlaylistEdit.delete(&$0, key: key) }
            return
        }
        guard let server = server else { throw PlexError("No server is chosen") }
        try await client.deletePlaylist(server: server, key: key)
        await reloadPlaylists()
    }

    // Swaps in a changed playlists list (songs stay as they are).
    private func edit(_ change: (inout [Playlist]) -> Void) {
        var lists = index.playlists
        change(&lists)
        setPlaylists(lists)
    }

    private func setPlaylists(_ lists: [Playlist]) {
        playlistEdits += 1
        index = index.with(playlists: lists)
        if !isFake { saver.save(index.library) }
    }

    // Reads the playlists from Plex again.
    func reloadPlaylists() async {
        let session = self.session
        let edits = playlistEdits
        var listed: Set<String>?
        guard !isFake, let server = server,
              let lists = try? await client.playlists(server: server, listed: { listed = $0 }),
              session == self.session else { return }
        forgetGonePlaylists(listed, server: server.machine, editsSeen: edits)
        setPlaylists(lists)
    }

    // Folders forget playlists Plex no longer has. Skipped when a change was made while asking.
    private func forgetGonePlaylists(_ listed: Set<String>?, server: String, editsSeen: Int) {
        guard let listed = listed, editsSeen == playlistEdits else { return }
        SmartPlaylistStore.shared.change { $0.prune(plexKeys: listed, server: server) }
    }

    private func fakeCounter() -> Int {
        fakeSerial += 1
        return fakeSerial
    }

    private func fakeItemID() -> String { "fi\(fakeCounter())" }
}
