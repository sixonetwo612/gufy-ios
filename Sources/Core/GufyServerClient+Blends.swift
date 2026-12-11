import Foundation

// Batch 9c (B3): blends on the Gufy server. See BlendService for each call.
extension GufyServerClient: BlendService {
    private struct CreateBody: Encodable { let usernames: [String] }

    private func decodeBlend<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw GufyError.server(200) }
        return value
    }

    // GET /api/blends
    func blends() async throws -> [BlendSummary] {
        let (status, data) = try await authorized("/api/blends", body: nil, method: "GET")
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        return try decodeBlend([BlendSummary].self, data)
    }

    // POST /api/blends {"usernames": [...]} -> 201 (200 also fine) + the summary.
    func createBlend(usernames: [String]) async throws -> BlendSummary {
        let body = try JSONEncoder().encode(CreateBody(usernames: usernames))
        let (status, data) = try await authorized("/api/blends", body: body, method: "POST")
        guard status == 201 || status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        return try decodeBlend(BlendSummary.self, data)
    }

    // POST /api/blends/{id}/join -> 204
    func joinBlend(id: String) async throws {
        let (status, data) = try await authorized("/api/blends/\(Self.blendPath(id))/join", body: Data("{}".utf8), method: "POST")
        guard status == 204 || status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
    }

    // DELETE /api/blends/{id}/me -> 204 (leave or decline)
    func leaveBlend(id: String) async throws {
        let (status, data) = try await authorized("/api/blends/\(Self.blendPath(id))/me", body: nil, method: "DELETE")
        guard status == 204 || status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
    }

    // GET /api/blends/{id}
    func blendMix(id: String) async throws -> BlendMix {
        let (status, data) = try await authorized("/api/blends/\(Self.blendPath(id))", body: nil, method: "GET")
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        return try decodeBlend(BlendMix.self, data)
    }

    // An id as one safe path piece.
    private static func blendPath(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? id
    }
}
