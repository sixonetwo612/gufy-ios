import Foundation

// Batch 9c (B2): the together calls Listen along needs on top of the party's (start, update, end).
extension GufyServerClient: ListenAlongService {
    private struct ReactBody: Encodable {
        let kind: String
        let text: String
    }

    // GET /api/together/{code}?since=N: the session as the server sees it now. 404 -> nil (the session is gone).
    // Looking at a session makes the caller a member of it.
    func togetherLook(code: String, since: Int) async throws -> TogetherSeen? {
        let path = "/api/together/\(Self.percentEncoded(code))?since=\(since)"
        let (status, data) = try await authorized(path, body: nil, method: "GET")
        if status == 404 { return nil }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let seen = try? JSONDecoder().decode(TogetherSeen.self, from: data) else { throw GufyError.server(200) }
        return seen
    }

    // POST /api/together/{code}/messages {"kind":"react","text":"fire"}. 429 (too fast) is dropped quietly.
    func togetherReact(code: String, reaction: Reaction) async throws {
        let body = try JSONEncoder().encode(ReactBody(kind: "react", text: reaction.rawValue))
        let path = "/api/together/\(Self.percentEncoded(code))/messages"
        let (status, data) = try await authorized(path, body: body, method: "POST")
        if status == 200 || status == 201 || status == 429 { return }
        throw GufyError.from(status: status, body: data, signingIn: false)
    }
}
