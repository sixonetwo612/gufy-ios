import Foundation

// Batch 5b: the party calls (gufy_server src/together.rs and src/party.rs). Every call is the signed-in account's (bearer token);
// web guests use the server's own page, never this client. Built by IE.
extension GufyServerClient {
    // POST /api/together {} -> the session this account hosts (a new one, or the one it already hosts).
    func togetherStart() async throws -> TogetherSession {
        throw GufyError.server(501) // TODO(IE)
    }

    // PUT /api/together/{code}?since=<large> {song, position_ms, playing}: what the host plays now. Answer ignored (the party view is
    // read with partyView). 404 -> GufyError.server(404) (the session ended).
    func togetherUpdate(code: String, song: PartySong?, positionMs: Int, playing: Bool) async throws {
        throw GufyError.server(501) // TODO(IE)
    }

    // DELETE /api/together/{code}: ends the session (and the party) for everyone. 404 counts as done.
    func togetherEnd(code: String) async throws {
        throw GufyError.server(501) // TODO(IE)
    }

    // PUT /api/together/{code}/party {on, per_guest} (host).
    func partySettings(code: String, on: Bool, perGuest: Int?) async throws -> PartyView {
        throw GufyError.server(501) // TODO(IE)
    }

    // GET /api/together/{code}/party. 404 -> nil (no such party, or it is off).
    func partyView(code: String) async throws -> PartyView? {
        throw GufyError.server(501) // TODO(IE)
    }

    // GET /api/together/{code}/party/search?q= (percent-encoded) -> songs of the HOST's library (at most 30).
    func partySearch(code: String, query: String) async throws -> [LibrarySongWire] {
        throw GufyError.server(501) // TODO(IE)
    }

    // POST /api/together/{code}/party/songs {key}. 409 -> GufyError.server(409) (at the limit, or the queue is full).
    func partyAdd(code: String, key: String) async throws -> PartyItem {
        throw GufyError.server(501) // TODO(IE)
    }

    // PUT /api/together/{code}/party/songs/{id}/vote {up}.
    func partyVote(code: String, id: Int, up: Bool) async throws -> PartyItem {
        throw GufyError.server(501) // TODO(IE)
    }

    // DELETE /api/together/{code}/party/songs/{id} (host, or the one who added it).
    func partyRemove(code: String, id: Int) async throws -> PartyView {
        throw GufyError.server(501) // TODO(IE)
    }

    // POST /api/together/{code}/party/songs/{id}/played (host).
    func partyPlayed(code: String, id: Int) async throws -> PartyView {
        throw GufyError.server(501) // TODO(IE)
    }

    // DELETE /api/together/{code}/guests/{name} (host; name percent-encoded as a path segment).
    func partyKick(code: String, name: String) async throws -> PartyView {
        throw GufyError.server(501) // TODO(IE)
    }
}
