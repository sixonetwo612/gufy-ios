import Foundation

extension PlexParse {
    // The record label in an album's metadata reply. Plex calls it "studio" (not yet checked against a real
    // reply); nil when it is missing or empty.
    static func albumLabel(_ json: Any) -> String? {
        guard let album = metadata(json).first as? JSON else { return nil }
        let label = text(album["studio"]).trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? nil : label
    }
}

extension PlexClient {
    // The record label of an album, read from the album's metadata page.
    func albumLabel(server: PlexServer, albumKey: String) async throws -> String? {
        let address = server.uri + "/library/metadata/\(PlexClient.encode(albumKey))"
        guard let url = URL(string: address) else { throw PlexError("bad address") }
        let json = try await getJSON(url, token: server.token, timeout: 15, tries: 2)
        return PlexParse.albumLabel(json)
    }
}
