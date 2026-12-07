import Foundation

// Batch 5b: the party calls (gufy_server src/together.rs and src/party.rs). Every call is the signed-in account's (bearer token);
// web guests use the server's own page, never this client. Built by IE.
extension GufyServerClient {
    // Letters, digits and - . _ ~ stay as they are; everything else is %-encoded (so "/", "?", "&", "#" and spaces are safe).
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private struct SessionBody: Encodable {}

    private struct UpdateBody: Encodable {
        let song: PartySong?
        let positionMs: Int
        let playing: Bool
        enum CodingKeys: String, CodingKey { case song, positionMs = "position_ms", playing }
        // A missing song is sent as null.
        func encode(to encoder: Encoder) throws {
            var box = encoder.container(keyedBy: CodingKeys.self)
            try box.encode(song, forKey: .song)
            try box.encode(positionMs, forKey: .positionMs)
            try box.encode(playing, forKey: .playing)
        }
    }

    private struct SettingsBody: Encodable {
        let on: Bool
        let perGuest: Int?
        enum CodingKeys: String, CodingKey { case on, perGuest = "per_guest" }
        func encode(to encoder: Encoder) throws {
            var box = encoder.container(keyedBy: CodingKeys.self)
            try box.encode(on, forKey: .on)
            try box.encodeIfPresent(perGuest, forKey: .perGuest)
        }
    }

    private struct KeyBody: Encodable { let key: String }
    private struct VoteBody: Encodable { let up: Bool }

    // One call: sends it, turns any status but 200 into a GufyError (409 stays server(409), so the screen can say "limit").
    private func partyCall(_ path: String, body: Data?, method: String) async throws -> Data {
        let (status, data) = try await authorized(path, body: body, method: method)
        guard status == 200 else {
            if status == 409 { throw GufyError.server(409) }
            throw GufyError.from(status: status, body: data, signingIn: false)
        }
        return data
    }

    private func decodeParty<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw GufyError.server(200) }
        return value
    }

    // POST /api/together {} -> the session this account hosts (a new one, or the one it already hosts).
    func togetherStart() async throws -> TogetherSession {
        let body = try JSONEncoder().encode(SessionBody())
        return try decodeParty(TogetherSession.self, try await partyCall("/api/together", body: body, method: "POST"))
    }

    // PUT /api/together/{code}?since=<large> {song, position_ms, playing}: what the host plays now. Answer ignored (the party view is
    // read with partyView). 404 -> GufyError.server(404) (the session ended).
    func togetherUpdate(code: String, song: PartySong?, positionMs: Int, playing: Bool) async throws {
        let body = try JSONEncoder().encode(UpdateBody(song: song, positionMs: positionMs, playing: playing))
        // `since` is set large so the server leaves out the chat lines (not needed here).
        _ = try await partyCall("/api/together/\(Self.encoded(code))?since=999999999999", body: body, method: "PUT")
    }

    // DELETE /api/together/{code}: ends the session (and the party) for everyone. 404 counts as done.
    func togetherEnd(code: String) async throws {
        let (status, data) = try await authorized("/api/together/\(Self.encoded(code))", body: nil, method: "DELETE")
        if status == 200 || status == 204 || status == 404 { return }
        throw GufyError.from(status: status, body: data, signingIn: false)
    }

    // PUT /api/together/{code}/party {on, per_guest} (host).
    func partySettings(code: String, on: Bool, perGuest: Int?) async throws -> PartyView {
        let body = try JSONEncoder().encode(SettingsBody(on: on, perGuest: perGuest))
        let data = try await partyCall("/api/together/\(Self.encoded(code))/party", body: body, method: "PUT")
        return try decodeParty(PartyView.self, data)
    }

    // GET /api/together/{code}/party. 404 -> nil (no such party, or it is off).
    func partyView(code: String) async throws -> PartyView? {
        let (status, data) = try await authorized("/api/together/\(Self.encoded(code))/party", body: nil, method: "GET")
        if status == 404 { return nil }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        return try decodeParty(PartyView.self, data)
    }

    // GET /api/together/{code}/party/search?q= (percent-encoded) -> songs of the HOST's library (at most 30).
    func partySearch(code: String, query: String) async throws -> [LibrarySongWire] {
        let path = "/api/together/\(Self.encoded(code))/party/search?q=\(Self.encoded(query))"
        return try decodeParty([LibrarySongWire].self, try await partyCall(path, body: nil, method: "GET"))
    }

    // POST /api/together/{code}/party/songs {key}. 409 -> GufyError.server(409) (at the limit, or the queue is full).
    func partyAdd(code: String, key: String) async throws -> PartyItem {
        let body = try JSONEncoder().encode(KeyBody(key: key))
        let data = try await partyCall("/api/together/\(Self.encoded(code))/party/songs", body: body, method: "POST")
        return try decodeParty(PartyItem.self, data)
    }

    // PUT /api/together/{code}/party/songs/{id}/vote {up}.
    func partyVote(code: String, id: Int, up: Bool) async throws -> PartyItem {
        let body = try JSONEncoder().encode(VoteBody(up: up))
        let data = try await partyCall("/api/together/\(Self.encoded(code))/party/songs/\(id)/vote", body: body, method: "PUT")
        return try decodeParty(PartyItem.self, data)
    }

    // DELETE /api/together/{code}/party/songs/{id} (host, or the one who added it).
    func partyRemove(code: String, id: Int) async throws -> PartyView {
        let data = try await partyCall("/api/together/\(Self.encoded(code))/party/songs/\(id)", body: nil, method: "DELETE")
        return try decodeParty(PartyView.self, data)
    }

    // POST /api/together/{code}/party/songs/{id}/played (host).
    func partyPlayed(code: String, id: Int) async throws -> PartyView {
        let data = try await partyCall("/api/together/\(Self.encoded(code))/party/songs/\(id)/played", body: nil, method: "POST")
        return try decodeParty(PartyView.self, data)
    }

    // DELETE /api/together/{code}/guests/{name} (host; name percent-encoded as a path segment).
    func partyKick(code: String, name: String) async throws -> PartyView {
        let data = try await partyCall("/api/together/\(Self.encoded(code))/guests/\(Self.encoded(name))", body: nil, method: "DELETE")
        return try decodeParty(PartyView.self, data)
    }
}
