import Foundation

// Batch 5b: sends the phone's library list to the Gufy server (PUT /api/library/songs) when it changed, so the server can find lyrics
// for every song and a party's guests can search the host's library. Built by IF.
//
// Rules: only while signed in to the Gufy server; never in -FakePlex/-FakeParty runs; the list and its fingerprint are worked out off the
// main thread; the last sent fingerprint is kept in UserDefaults `library.sentFingerprint` (an empty server count sends again anyway);
// at most one upload at a time; a 404 (server too old) stops tries until the next launch. Routine sends (from Search) only on Wi-Fi
// without Low Data Mode; `force` (a party starting) sends on any network.
@MainActor
final class LibraryUploader {
    static let shared = LibraryUploader()

    // True when the server has this library list (sent now, or already up to date).
    @discardableResult
    func uploadIfNeeded(tracks: [Track], client: GufyServerClient, force: Bool = false) async -> Bool {
        false // TODO(IF)
    }
}
