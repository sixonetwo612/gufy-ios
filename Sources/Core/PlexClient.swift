import Foundation

// Talks to plex.tv and to the user's Plex server (ported from secret_player's plex.rs).
// All calls are async. Tokens go in a request header, never into the log.
final class PlexClient: @unchecked Sendable {
    static let product = "Gufy Player"
    static let pageSize = 200

    let clientID: String
    fileprivate let session: URLSession
    private let retryDelay: Double

    // `session` is swapped for a stubbed one in tests; `retryDelay` is in seconds.
    init(clientID: String, session: URLSession = .shared, retryDelay: Double = 0.6) {
        self.clientID = clientID
        self.session = session
        self.retryDelay = retryDelay
    }

    // MARK: requests

    // A request with Plex's identifying headers (and the token, when given).
    func makeRequest(_ url: URL, token: String?, timeout: TimeInterval, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(clientID, forHTTPHeaderField: "X-Plex-Client-Identifier")
        request.setValue(PlexClient.product, forHTTPHeaderField: "X-Plex-Product")
        request.setValue(version, forHTTPHeaderField: "X-Plex-Version")
        request.setValue("iOS", forHTTPHeaderField: "X-Plex-Platform")
        request.setValue("iPhone", forHTTPHeaderField: "X-Plex-Device")
        request.setValue(PlexClient.product, forHTTPHeaderField: "X-Plex-Device-Name")
        if let token = token {
            request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        }
        return request
    }

    private struct Failure: Error {
        let message: String
        let retry: Bool
        var status: Int? = nil
    }

    // One try at fetching JSON. Messages name only the path, so no address or token leaks.
    private func fetchOnce(_ request: URLRequest) async -> Result<Any, Failure> {
        let place = request.url?.path ?? "?"
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            return .failure(Failure(message: "\(place): \(error.localizedDescription)", retry: true))
        }
        let (data, response) = result
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            return .failure(Failure(message: "\(place) answered \(http.statusCode)", retry: http.statusCode >= 500,
                                    status: http.statusCode))
        }
        do {
            return .success(try PlexParse.object(from: data))
        } catch {
            return .failure(Failure(message: "\(place): the answer was not JSON", retry: false))
        }
    }

    // Dropped connections happen, especially over the relay, so up to 3 tries are made.
    func getJSON(_ url: URL, token: String?, timeout: TimeInterval, method: String = "GET", tries: Int = 3) async throws -> Any {
        let request = makeRequest(url, token: token, timeout: timeout, method: method)
        var last = "no answer"
        var lastStatus: Int?
        for attempt in 0..<tries {
            if attempt > 0 {
                try await Task.sleep(nanoseconds: UInt64(retryDelay * Double(attempt) * 1_000_000_000))
            }
            switch await fetchOnce(request) {
            case .success(let json):
                return json
            case .failure(let failure):
                last = failure.message
                lastStatus = failure.status
                if !failure.retry {
                    throw PlexError(last, status: lastStatus)
                }
            }
        }
        throw PlexError(last, status: lastStatus)
    }

    private func url(_ text: String) throws -> URL {
        guard let url = URL(string: text) else { throw PlexError("bad address") }
        return url
    }

    // MARK: sign-in

    // Where a new PIN is asked for. A strong PIN has a long code for the approve page's
    // link; the other kind has a short 4-character code the user types on plex.tv/link.
    static func pinRequestURL(kind: PinKind) -> URL {
        switch kind {
        case .strong: return URL(string: "https://plex.tv/api/v2/pins?strong=true")!
        case .code: return URL(string: "https://plex.tv/api/v2/pins")!
        }
    }

    // Asks plex.tv for a sign-in PIN of the given kind.
    func startPin(kind: PinKind = .strong) async throws -> PlexPin {
        let json = try await getJSON(PlexClient.pinRequestURL(kind: kind),
                                     token: nil, timeout: 15, method: "POST", tries: 1)
        guard let pin = PlexParse.pin(json) else { throw PlexError("Plex sent no PIN") }
        return pin
    }

    // The in-app sign-in sheet needs a scheme to watch for. Plex is never told about it
    // (no forwardUrl), so the sheet only closes when the user taps Cancel/Done.
    static let callbackScheme = "gufy-auth"

    // The page where the user types a short code (the "Use a code instead" way).
    static let linkURL = URL(string: "https://plex.tv/link")!

    // The page where the account owner approves this app: exactly the desktop player's
    // address. Everything after "#?" is read by Plex's web page like a query, so each
    // value is percent-encoded.
    func authURL(code: String) -> URL? {
        let id = PlexClient.encode(clientID)
        let pin = PlexClient.encode(code)
        let product = PlexClient.encode(PlexClient.product)
        return URL(string: "https://app.plex.tv/auth#?clientID=\(id)&code=\(pin)"
                   + "&context%5Bdevice%5D%5Bproduct%5D=\(product)")
    }

    // The account token once the PIN is approved, nil while it is still waiting.
    func pollPin(id: Int) async throws -> String? {
        let json = try await getJSON(try url("https://plex.tv/api/v2/pins/\(id)"), token: nil, timeout: 15)
        return PlexParse.authToken(json)
    }

    // MARK: servers

    // Servers on the account that answer, each through its best address. Every address
    // of every server is tried at once, and one only counts when the server answering is
    // the one listed. The order of `listedServer` decides which answer wins.
    func servers(accountToken: String) async throws -> [PlexServer] {
        let json = try await getJSON(try url("https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1"),
                                     token: accountToken, timeout: 15)
        let listed = ((json as? [Any]) ?? []).compactMap {
            PlexParse.listedServer($0, accountToken: accountToken)
        }

        let answered: [[Bool]] = await withTaskGroup(of: (Int, Int, Bool).self, returning: [[Bool]].self) { group in
            for (s, server) in listed.enumerated() {
                for (c, uri) in server.connections.enumerated() {
                    group.addTask {
                        let ok = await self.answers(uri: uri, token: server.token, machine: server.machine)
                        return (s, c, ok)
                    }
                }
            }
            var table = listed.map { Array(repeating: false, count: $0.connections.count) }
            for await row in group {
                table[row.0][row.1] = row.2
            }
            return table
        }

        var found: [PlexServer] = []
        for (s, server) in listed.enumerated() {
            guard let at = answered[s].firstIndex(of: true) else { continue }
            let local = at < server.local.count ? server.local[at] : false
            found.append(PlexServer(name: server.name, uri: server.connections[at],
                                    machine: server.machine ?? "", remote: !local, token: server.token))
        }
        return found
    }

    // Whether the server answers at an address and is the one it should be (an address on
    // the home network could be someone else's machine). An unreadable answer counts as yes.
    func answers(uri: String, token: String, machine: String?) async -> Bool {
        guard let address = URL(string: uri + "/identity") else { return false }
        let request = makeRequest(address, token: token, timeout: 4)
        guard let result = try? await session.data(for: request) else { return false }
        let (data, response) = result
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            return false
        }
        guard let machine = machine else { return true }
        guard let json = try? PlexParse.object(from: data),
              let said = PlexParse.machineIdentifier(json) else { return true }
        return said == machine
    }

    // MARK: library

    // Keys of the server's music libraries.
    func musicSections(server: PlexServer) async throws -> [String] {
        let json = try await getJSON(try url(server.uri + "/library/sections"), token: server.token, timeout: 20)
        return PlexParse.musicSections(json)
    }

    // Every song of one music library, read 200 at a time.
    // `progress` hears (read so far, total) after each page.
    func tracks(server: PlexServer, section: String,
                progress: (@MainActor (Int, Int) -> Void)? = nil) async throws -> [Track] {
        var all: [Track] = []
        var start = 0
        while true {
            let address = server.uri + "/library/sections/\(PlexClient.encode(section))/all?type=10&includeGuids=1"
                + "&X-Plex-Container-Start=\(start)&X-Plex-Container-Size=\(PlexClient.pageSize)"
            let json = try await getJSON(try url(address), token: server.token, timeout: 120)
            let page = PlexParse.tracksPage(json)
            if page.count == 0 { break }
            all.append(contentsOf: page.tracks)
            start += page.count
            if let progress = progress {
                await progress(start, max(page.total, start))
            }
            if start >= page.total { break }
        }
        return all
    }

    // Audio playlists with their songs. A playlist that cannot be read is skipped.
    // `listed` hears every playlist's key, only when Plex really answered with the list.
    func playlists(server: PlexServer, listed: (@MainActor (Set<String>) -> Void)? = nil) async throws -> [Playlist] {
        let json = try await getJSON(try url(server.uri + "/playlists?playlistType=audio"), token: server.token, timeout: 60)
        var result: [Playlist] = []
        let entries = PlexParse.playlistList(json)
        await listed?(Set(entries.map { $0.key }))
        for entry in entries {
            let address = server.uri + "/playlists/\(PlexClient.encode(entry.key))/items"
            guard let items = try? await getJSON(try url(address), token: server.token, timeout: 60) else { continue }
            let found = PlexParse.playlistEntries(items)
            result.append(Playlist(key: entry.key, title: entry.title, tracks: found.tracks, itemIDs: found.itemIDs))
        }
        return result
    }

    // MARK: playlist writes

    // How many song ids go in one request.
    static let playlistChunk = 200

    // The "uri" Plex wants for adding songs (not yet percent-encoded).
    static func playlistURI(server: PlexServer, ids: [String]) -> String {
        return "server://\(server.machine)/\(PlexClient.libraryIdentifier)/library/metadata/" + ids.joined(separator: ",")
    }

    // Makes a playlist (the first chunk of songs with it, the rest added after) and returns its key.
    func createPlaylist(server: PlexServer, title: String, trackKeys: [String]) async throws -> String {
        let chunks = PlexClient.chunks(trackKeys)
        var address = server.uri + "/playlists?type=audio&title=\(PlexClient.encode(title))&smart=0"
        if let first = chunks.first {
            address += "&uri=" + PlexClient.encode(PlexClient.playlistURI(server: server, ids: first))
        }
        let data = try await write(address, token: server.token, method: "POST")
        guard let json = try? PlexParse.object(from: data),
              let key = PlexParse.playlistList(json).first?.key else {
            throw PlexError("Plex did not say which playlist it made")
        }
        if chunks.count > 1 {
            try await addToPlaylist(server: server, key: key, trackKeys: Array(trackKeys.dropFirst(chunks[0].count)))
        }
        return key
    }

    // Adds songs to the end of a playlist.
    func addToPlaylist(server: PlexServer, key: String, trackKeys: [String]) async throws {
        for chunk in PlexClient.chunks(trackKeys) {
            let uri = PlexClient.encode(PlexClient.playlistURI(server: server, ids: chunk))
            _ = try await write(server.uri + "/playlists/\(PlexClient.encode(key))/items?uri=\(uri)",
                                token: server.token, method: "PUT")
        }
    }

    // Takes one entry out of a playlist.
    func removeFromPlaylist(server: PlexServer, key: String, itemID: String) async throws {
        _ = try await write(server.uri + "/playlists/\(PlexClient.encode(key))/items/\(PlexClient.encode(itemID))",
                            token: server.token, method: "DELETE")
    }

    // Moves one entry to sit after another (`after` nil = to the top).
    func movePlaylistItem(server: PlexServer, key: String, itemID: String, after: String?) async throws {
        var address = server.uri + "/playlists/\(PlexClient.encode(key))/items/\(PlexClient.encode(itemID))/move"
        if let after = after { address += "?after=\(PlexClient.encode(after))" }
        _ = try await write(address, token: server.token, method: "PUT")
    }

    func renamePlaylist(server: PlexServer, key: String, title: String) async throws {
        _ = try await write(server.uri + "/playlists/\(PlexClient.encode(key))?title=\(PlexClient.encode(title))",
                            token: server.token, method: "PUT")
    }

    func deletePlaylist(server: PlexServer, key: String) async throws {
        _ = try await write(server.uri + "/playlists/\(PlexClient.encode(key))", token: server.token, method: "DELETE")
    }

    // Song ids split into requests of at most `playlistChunk`.
    static func chunks(_ ids: [String]) -> [[String]] {
        return stride(from: 0, to: ids.count, by: playlistChunk).map {
            Array(ids[$0..<min($0 + playlistChunk, ids.count)])
        }
    }

    // One write to the server. It is tried once only: a repeat could add songs twice.
    private func write(_ address: String, token: String, method: String) async throws -> Data {
        guard let url = URL(string: address) else { throw PlexError("bad address") }
        let request = makeRequest(url, token: token, timeout: 30, method: method)
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            throw PlexError("\(url.path): \(error.localizedDescription)")
        }
        if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PlexError("\(url.path) answered \(http.statusCode)", status: http.statusCode)
        }
        return result.0
    }

    // The whole library: every music section, then the playlists.
    func library(server: PlexServer, progress: (@MainActor (Int, Int) -> Void)? = nil,
                 listed: (@MainActor (Set<String>) -> Void)? = nil) async throws -> MusicLibrary {
        var all: [Track] = []
        for section in try await musicSections(server: server) {
            all.append(contentsOf: try await tracks(server: server, section: section, progress: progress))
        }
        let lists = (try? await playlists(server: server, listed: listed)) ?? []
        return MusicLibrary(tracks: all, playlists: lists, fetchedAt: Date())
    }

    // MARK: covers

    // A request for a cover through Plex's photo transcoder, `side` pixels square.
    // `upscale` lets small pictures grow (thumbnails); large covers keep their size.
    static func coverRequest(server: PlexServer, thumb: String, side: Int, upscale: Bool = true) -> URLRequest? {
        let query = "width=\(side)&height=\(side)&minSize=1&upscale=\(upscale ? 1 : 0)&url=\(encode(thumb))"
        guard let url = URL(string: server.uri + "/photo/:/transcode?" + query) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        request.setValue(server.token, forHTTPHeaderField: "X-Plex-Token")
        return request
    }

    // The cover path of one song, read from its metadata page (for a large cover).
    func largeCoverThumb(server: PlexServer, trackKey: String) async throws -> String? {
        let address = server.uri + "/library/metadata/\(PlexClient.encode(trackKey))"
        let json = try await getJSON(try url(address), token: server.token, timeout: 20)
        return PlexParse.coverThumb(json)
    }

    // The file path of one song, read from its metadata page (only AutoMix needs it, and only
    // for a song whose saved library entry has no path).
    func filePath(server: PlexServer, trackKey: String) async throws -> String? {
        let address = server.uri + "/library/metadata/\(PlexClient.encode(trackKey))"
        let json = try await getJSON(try url(address), token: server.token, timeout: 20, tries: 2)
        return PlexParse.filePath(fromMetadata: json)
    }

    // Percent-encodes everything except letters, digits and "-._~".
    static func encode(_ text: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

// MARK: listening sync (scrobbles and ratings)

extension PlexClient: PlexSyncing {
    static let libraryIdentifier = "com.plexapp.plugins.library"

    // One request whose answer body does not matter, only the HTTP status. Failures say only the path.
    private func perform(_ address: String, token: String, method: String) async throws {
        guard let url = URL(string: address) else { throw PlexError("bad address") }
        let request = makeRequest(url, token: token, timeout: 15, method: method)
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            throw PlexError("\(url.path): \(error.localizedDescription)")
        }
        if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PlexError("\(url.path) answered \(http.statusCode)", status: http.statusCode)
        }
    }

    // Tells Plex a song was played (it raises the song's play count).
    func scrobble(server: PlexServer, key: String) async throws {
        let address = server.uri + "/:/scrobble?key=\(PlexClient.encode(key))&identifier=\(PlexClient.libraryIdentifier)"
        try await perform(address, token: server.token, method: "GET")
    }

    // Rates a song: 10 = liked, -1 = take the rating away.
    func rate(server: PlexServer, key: String, rating: Int) async throws {
        let address = server.uri + "/:/rate?key=\(PlexClient.encode(key))&identifier=\(PlexClient.libraryIdentifier)&rating=\(rating)"
        try await perform(address, token: server.token, method: "PUT")
    }
}

// MARK: lyrics

// A lyrics file attached to a song on the Plex server (a Stream with streamType 4).
struct PlexLyricStream: Equatable {
    let key: String       // e.g. "/library/streams/123"
    let format: String    // "lrc" (timed) or "txt" (plain), lower case
}

// What the lyrics loader needs from Plex (a stub in tests).
protocol PlexLyricsFetching {
    func lyricStreams(server: PlexServer, trackKey: String) async throws -> [PlexLyricStream]
    func lyricText(server: PlexServer, streamKey: String) async throws -> String
}

extension PlexParse {
    // The lyrics streams in a song's metadata reply, timed ones first.
    static func lyricStreams(_ json: Any) -> [PlexLyricStream] {
        var found: [PlexLyricStream] = []
        for item in metadata(json) {
            guard let song = item as? JSON else { continue }
            for media in (song["Media"] as? [Any]) ?? [] {
                for part in ((media as? JSON)?["Part"] as? [Any]) ?? [] {
                    for entry in ((part as? JSON)?["Stream"] as? [Any]) ?? [] {
                        guard let stream = entry as? JSON, int(stream["streamType"]) == 4,
                              let key = stream["key"] as? String, key.hasPrefix("/") else { continue }
                        var format = text(stream["format"]).lowercased()
                        if format.isEmpty { format = text(stream["codec"]).lowercased() }
                        found.append(PlexLyricStream(key: key, format: format))
                    }
                }
            }
        }
        // Timed lyrics are worth more than plain ones.
        return found.filter { $0.format == "lrc" } + found.filter { $0.format != "lrc" }
    }
}

extension PlexClient: PlexLyricsFetching {
    // The song's lyrics streams, read from its metadata page.
    func lyricStreams(server: PlexServer, trackKey: String) async throws -> [PlexLyricStream] {
        let address = server.uri + "/library/metadata/\(PlexClient.encode(trackKey))"
        let json = try await getJSON(try URLValue.make(address), token: server.token, timeout: 20, tries: 2)
        return PlexParse.lyricStreams(json)
    }

    // The text of one lyrics stream.
    func lyricText(server: PlexServer, streamKey: String) async throws -> String {
        let url = try URLValue.make(server.uri + streamKey)
        var request = makeRequest(url, token: server.token, timeout: 20)
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            throw PlexError("\(url.path): \(error.localizedDescription)")
        }
        if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PlexError("\(url.path) answered \(http.statusCode)", status: http.statusCode)
        }
        return String(decoding: result.0, as: UTF8.self)
    }
}

private enum URLValue {
    static func make(_ text: String) throws -> URL {
        guard let url = URL(string: text) else { throw PlexError("bad address") }
        return url
    }
}
