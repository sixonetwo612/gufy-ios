import Foundation

// Phase 6 part A contract: the account on the user's own Gufy server (sign-in, token refresh, listens).
// The names and signatures below are fixed; the bodies are filled in by the "server" builder.
// Nothing here runs on a timer: work happens only when the user acts, a song counts as played,
// or the app becomes active or goes to the background.
@MainActor
final class GufyAccountModel: ObservableObject {
    // The signed-in username, or nil when signed out.
    @Published private(set) var username: String?

    init() {
        // TODO(server): load the saved account (refresh token in the Keychain, name in UserDefaults).
    }

    // The small line under "Gufy server" in Settings.
    // Examples: "Signed in as sam", "Not signed in".
    var statusText: String {
        if let name = username { return "Signed in as \(name)" }
        return "Not signed in"
    }

    // Called by ListeningModel each time a play counts (the same rule as the Plex scrobble).
    // Queues one listen on disk when signed in; does nothing when signed out. Sends nothing by itself.
    func recordListen(title: String, artist: String, album: String?, seconds: Int, playedAt: Date) {
        // TODO(server)
    }

    // Sends the queued listens in batches when signed in. Called when the app becomes active,
    // when it goes to the background, and right after signing in. Never on a timer.
    func flush() {
        // TODO(server)
    }
}
