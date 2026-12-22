import Foundation

// Lets the lyrics loader ask the Gufy server only while the account is signed in (checked at call time).
struct AccountLyricsFetcher: ServerLyricsFetching {
    let client: GufyServerClient
    let isSignedIn: @MainActor @Sendable () -> Bool

    func songLyrics(key: String) async throws -> ServerSongLyrics? {
        guard await isSignedIn() else { throw ServerLyricsError.notSignedIn }
        return try await client.songLyrics(key: key)
    }
}
