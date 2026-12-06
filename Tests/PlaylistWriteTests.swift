import XCTest
@testable import GufyPlayer

final class PlaylistWriteTests: XCTestCase {
    private let server = PlexServer(name: "Test", uri: "https://server.example.invalid:32400",
                                    machine: "machine-a", remote: false, token: "fake-server-token")

    private func client() -> PlexClient {
        return PlexClient(clientID: "test-client", session: StubURLProtocol.session(), retryDelay: 0.01)
    }

    private func query(_ request: URLRequest, _ name: String) -> String? {
        guard let url = request.url,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return parts.queryItems?.first(where: { $0.name == name })?.value
    }

    private let created = #"{"MediaContainer": {"size": 1, "Metadata": [{"ratingKey": "900", "title": "Mine"}]}}"#

    func testCreateIsAPostWithTitleAndUri() async throws {
        StubURLProtocol.reset { _ in (200, self.created) }
        let key = try await client().createPlaylist(server: server, title: "Road & Rain", trackKeys: ["11", "12"])
        XCTAssertEqual(key, "900")
        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/playlists")
        XCTAssertEqual(query(request, "type"), "audio")
        XCTAssertEqual(query(request, "smart"), "0")
        XCTAssertEqual(query(request, "title"), "Road & Rain")
        XCTAssertEqual(query(request, "uri"), "server://machine-a/com.plexapp.plugins.library/library/metadata/11,12")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Plex-Token"), "fake-server-token")
        // The "&" in the title must be escaped so it does not start a new query item.
        XCTAssertTrue(request.url?.absoluteString.contains("title=Road%20%26%20Rain") ?? false)
    }

    func testLongListIsSentInChunksOf200() async throws {
        StubURLProtocol.reset { _ in (200, self.created) }
        let keys = (0..<450).map { String($0) }
        _ = try await client().createPlaylist(server: server, title: "Big", trackKeys: keys)
        let requests = StubURLProtocol.requests
        XCTAssertEqual(requests.map { $0.httpMethod }, ["POST", "PUT", "PUT"])
        XCTAssertEqual(requests[1].url?.path, "/playlists/900/items")
        let sizes = requests.map { (query($0, "uri") ?? "").split(separator: "/").last!.split(separator: ",").count }
        XCTAssertEqual(sizes, [200, 200, 50])
    }

    func testAddRemoveMoveRenameDeleteRequests() async throws {
        StubURLProtocol.reset { _ in (200, "") }
        let plex = client()
        try await plex.addToPlaylist(server: server, key: "5", trackKeys: ["7"])
        try await plex.removeFromPlaylist(server: server, key: "5", itemID: "31")
        try await plex.movePlaylistItem(server: server, key: "5", itemID: "31", after: "30")
        try await plex.movePlaylistItem(server: server, key: "5", itemID: "31", after: nil)
        try await plex.renamePlaylist(server: server, key: "5", title: "New name")
        try await plex.deletePlaylist(server: server, key: "5")
        let requests = StubURLProtocol.requests
        XCTAssertEqual(requests.map { $0.httpMethod }, ["PUT", "DELETE", "PUT", "PUT", "PUT", "DELETE"])
        XCTAssertEqual(requests.map { $0.url?.path }, ["/playlists/5/items", "/playlists/5/items/31",
                                                        "/playlists/5/items/31/move", "/playlists/5/items/31/move",
                                                        "/playlists/5", "/playlists/5"])
        XCTAssertEqual(query(requests[0], "uri"), "server://machine-a/com.plexapp.plugins.library/library/metadata/7")
        XCTAssertEqual(query(requests[2], "after"), "30")
        XCTAssertNil(query(requests[3], "after"))
        XCTAssertEqual(query(requests[4], "title"), "New name")
    }

    func testFailedWriteSaysWhichPathAndIsNotRetried() async throws {
        StubURLProtocol.reset { _ in (500, "") }
        do {
            try await client().deletePlaylist(server: server, key: "5")
            XCTFail("should have failed")
        } catch let error as PlexError {
            XCTAssertEqual(error.status, 500)
            XCTAssertFalse(error.message.contains("fake-server-token"))
        }
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func testPlaylistItemIDsAreParsedInOrder() throws {
        let body = #"""
        {"MediaContainer": {"Metadata": [
          {"ratingKey": "11", "title": "One", "playlistItemID": 301, "Media": [{"Part": [{"key": "/library/parts/11/file.mp3"}]}]},
          {"ratingKey": "12", "title": "Two", "playlistItemID": "302", "Media": [{"Part": [{"key": "/library/parts/12/file.mp3"}]}]}
        ]}}
        """#
        let found = PlexParse.playlistEntries(try PlexParse.object(from: Data(body.utf8)))
        XCTAssertEqual(found.tracks.map { $0.key }, ["11", "12"])
        XCTAssertEqual(found.itemIDs, ["301", "302"])
    }

    func testOldSavedPlaylistWithoutItemIDsStillLoads() throws {
        let text = #"{"key":"p","title":"Old","tracks":[]}"#
        let list = try JSONDecoder().decode(Playlist.self, from: Data(text.utf8))
        XCTAssertEqual(list.itemIDs, [])
    }

    func testDragReplaysAsMoves() {
        // Drag "a" (index 0) to the end of [a, b, c]: a goes after c.
        let steps = PlaylistEdit.moves(ids: ["a", "b", "c"], source: IndexSet(integer: 0), destination: 3)
        XCTAssertEqual(steps.map { $0.itemID }, ["a"])
        XCTAssertEqual(steps.map { $0.after }, ["c"])
        // Drag "c" to the top.
        let top = PlaylistEdit.moves(ids: ["a", "b", "c"], source: IndexSet(integer: 2), destination: 0)
        XCTAssertEqual(top.map { $0.itemID }, ["c"])
        XCTAssertEqual(top.map { $0.after }, [nil])
    }
}
