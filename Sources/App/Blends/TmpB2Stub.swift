import Foundation
// TEMPORARY (B3 branch only, removed before report): lets the branch compile while B2's fake is a stub.
extension FakeListenAlongServer {
    func partySettings(code: String, on: Bool, perGuest: Int?) async throws -> PartyView { throw GufyError.server(501) }
    func partyView(code: String) async throws -> PartyView? { nil }
    func partySearch(code: String, query: String) async throws -> [LibrarySongWire] { [] }
    func partyAdd(code: String, key: String) async throws -> PartyItem { throw GufyError.server(501) }
    func partyVote(code: String, id: Int, up: Bool) async throws -> PartyItem { throw GufyError.server(501) }
    func partyRemove(code: String, id: Int) async throws -> PartyView { throw GufyError.server(501) }
    func partyPlayed(code: String, id: Int) async throws -> PartyView { throw GufyError.server(501) }
    func partyKick(code: String, name: String) async throws -> PartyView { throw GufyError.server(501) }
}
