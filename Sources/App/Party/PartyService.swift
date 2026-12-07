import Foundation

// What PartyModel needs from a server. The real one is GufyServerClient (the same calls, see GufyServerClient+Party.swift);
// -FakeParty and the tests use FakePartyServer instead.
protocol PartyService: AnyObject {
    func togetherStart() async throws -> TogetherSession
    func togetherUpdate(code: String, song: PartySong?, positionMs: Int, playing: Bool) async throws
    func togetherEnd(code: String) async throws
    func partySettings(code: String, on: Bool, perGuest: Int?) async throws -> PartyView
    func partyView(code: String) async throws -> PartyView?
    func partySearch(code: String, query: String) async throws -> [LibrarySongWire]
    func partyAdd(code: String, key: String) async throws -> PartyItem
    func partyVote(code: String, id: Int, up: Bool) async throws -> PartyItem
    func partyRemove(code: String, id: Int) async throws -> PartyView
    func partyPlayed(code: String, id: Int) async throws -> PartyView
    func partyKick(code: String, name: String) async throws -> PartyView
}

extension GufyServerClient: PartyService {}
