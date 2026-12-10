import Foundation

// Batch 9c (B3): blends on the Gufy server. See BlendService for each call.
extension GufyServerClient: BlendService {
    func blends() async throws -> [BlendSummary] { [] } // TODO(B3)
    func createBlend(usernames: [String]) async throws -> BlendSummary { throw GufyError.server(501) } // TODO(B3)
    func joinBlend(id: String) async throws {} // TODO(B3)
    func leaveBlend(id: String) async throws {} // TODO(B3)
    func blendMix(id: String) async throws -> BlendMix { throw GufyError.server(501) } // TODO(B3)
}
