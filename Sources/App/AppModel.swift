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
    @Published var authURL: URL?
    @Published var message: String?          // a status or error line for the user
    @Published var isRefreshing = false
    @Published var isLookingForServers = false

    // True with the -FakePlex launch argument: a built-in library, no network.
    let isFake: Bool
    private let cache = LibraryCache(folder: LibraryCache.defaultFolder())
    private let client = PlexClient(clientID: AppModel.clientID())
    private var signInTask: Task<Void, Never>?

    init() {
        isFake = ProcessInfo.processInfo.arguments.contains("-FakePlex")
        if isFake {
            index = LibraryIndex(library: FakeLibrary.make())
            server = FakeLibrary.server
            phase = .ready
            Log.shared.write("fake library loaded")
        } else {
            start()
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
            return
        }
        if var saved = cache.loadServer(), let token = Keychain.get(Keychain.serverToken) {
            saved.token = token
            server = saved
            if let library = cache.loadLibrary() {
                index = LibraryIndex(library: library)
            }
            phase = .ready
            refresh()
        } else {
            phase = .choosingServer
            Task { await findServers() }
        }
    }

    // MARK: sign-in

    func beginSignIn() {
        signInTask?.cancel()
        message = nil
        signInTask = Task { [weak self] in
            await self?.runSignIn()
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        pinCode = nil
        authURL = nil
    }

    private func runSignIn() async {
        do {
            let pin = try await client.startPin()
            pinCode = pin.code
            authURL = client.authURL(code: pin.code)
            Log.shared.write("sign-in: waiting for the PIN to be approved")
            // Ask every 2 seconds, for up to 15 minutes.
            for _ in 0..<450 {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                if let token = try? await client.pollPin(id: pin.id) {
                    Keychain.set(token, for: Keychain.accountToken)
                    Log.shared.write("sign-in: approved")
                    pinCode = nil
                    authURL = nil
                    phase = .choosingServer
                    await findServers()
                    return
                }
            }
            message = "The sign-in code ran out. Try again."
            pinCode = nil
            authURL = nil
        } catch is CancellationError {
            return
        } catch {
            message = "Could not start sign-in: \(error.localizedDescription)"
            Log.shared.write("sign-in failed: \(error.localizedDescription)")
            pinCode = nil
            authURL = nil
        }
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
        isRefreshing = true
        defer { isRefreshing = false }

        // Find the best address again (home Wi-Fi or away), keeping the same server.
        if !current.machine.isEmpty,
           let account = Keychain.get(Keychain.accountToken),
           let found = try? await client.servers(accountToken: account),
           let same = found.first(where: { $0.machine == current.machine }) {
            current = same
            server = same
            Keychain.set(same.token, for: Keychain.serverToken)
            try? cache.saveServer(same)
        }

        do {
            message = index.tracks.isEmpty ? "Loading your library…" : nil
            let library = try await client.library(server: current) { [weak self] done, total in
                guard let self = self, self.index.tracks.isEmpty else { return }
                self.message = "Loading songs: \(done) of \(total)"
            }
            index = LibraryIndex(library: library)
            try? cache.saveLibrary(library)
            message = nil
            Log.shared.write("library loaded: \(library.tracks.count) songs, \(library.playlists.count) playlists")
        } catch {
            message = "Could not refresh the library: \(error.localizedDescription)"
            Log.shared.write("library refresh failed: \(error.localizedDescription)")
        }
    }

    func signOut() {
        cancelSignIn()
        Keychain.delete(Keychain.accountToken)
        Keychain.delete(Keychain.serverToken)
        cache.clear()
        index = LibraryIndex(library: MusicLibrary.empty)
        server = nil
        servers = []
        message = nil
        phase = .signedOut
        Log.shared.write("signed out")
    }
}
