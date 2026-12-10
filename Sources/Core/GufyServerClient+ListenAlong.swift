import Foundation

// Batch 9c (B2): the together calls Listen along needs on top of the party's (start, update, end).
extension GufyServerClient: ListenAlongService {
    func togetherLook(code: String, since: Int) async throws -> TogetherSeen? { nil } // TODO(B2)
    func togetherReact(code: String, reaction: Reaction) async throws {} // TODO(B2)
}
