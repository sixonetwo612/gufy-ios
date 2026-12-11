import Foundation

// Batch 9c (B1): follows, now playing and the sharing switch on the Gufy server. See FriendsService for each call.
extension GufyServerClient: FriendsService {
    private struct FollowBody: Encodable { let username: String }
    private struct ShareBody: Encodable {
        let shareActivity: Bool
        enum CodingKeys: String, CodingKey { case shareActivity = "share_activity" }
    }
    private struct PresenceBody: Encodable {
        let playing: FriendPlaying?
        enum CodingKeys: String, CodingKey { case playing }
        // Nothing playing is sent as an explicit null.
        func encode(to encoder: Encoder) throws {
            var box = encoder.container(keyedBy: CodingKeys.self)
            try box.encode(playing, forKey: .playing)
        }
    }
    private struct PresenceAnswer: Decodable { let shared: Bool }

    // GET /api/social/following -> [{"username"}]
    func following() async throws -> [FriendName] {
        let (status, data) = try await authorized("/api/social/following", body: nil, method: "GET")
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let list = try? JSONDecoder().decode([FriendName].self, from: data) else { throw GufyError.server(200) }
        return list
    }

    // POST /api/social/follow {"username"} -> 204. 404 = no such user, 422 = yourself (both stay as .server(code)).
    func follow(username: String) async throws {
        let body = try JSONEncoder().encode(FollowBody(username: username))
        let (status, data) = try await authorized("/api/social/follow", body: body, method: "POST")
        if status == 200 || status == 204 { return }
        if status == 404 || status == 422 { throw GufyError.server(status) }
        throw GufyError.from(status: status, body: data, signingIn: false)
    }

    // DELETE /api/social/follow/{username} -> 204 (also fine when not followed).
    func unfollow(username: String) async throws {
        let (status, data) = try await authorized("/api/social/follow/\(Self.percentEncoded(username))", body: nil, method: "DELETE")
        if status == 200 || status == 204 || status == 404 { return }
        throw GufyError.from(status: status, body: data, signingIn: false)
    }

    // GET /api/social/activity -> a bare array of followed users who play now.
    func friendsActivity() async throws -> [FriendActivity] {
        let (status, data) = try await authorized("/api/social/activity", body: nil, method: "GET")
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let list = try? JSONDecoder().decode([FriendActivity].self, from: data) else { throw GufyError.server(200) }
        return list
    }

    // PUT /api/social/presence {"playing": {...} | null} -> {"shared": bool}
    func sendPresence(_ playing: FriendPlaying?) async throws -> Bool {
        let body = try JSONEncoder().encode(PresenceBody(playing: playing))
        let (status, data) = try await authorized("/api/social/presence", body: body, method: "PUT")
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        return (try? JSONDecoder().decode(PresenceAnswer.self, from: data))?.shared ?? false
    }

    // PATCH /api/me {"share_activity": on}; the answer is ignored.
    func setShareActivity(_ on: Bool) async throws {
        let body = try JSONEncoder().encode(ShareBody(shareActivity: on))
        let (status, data) = try await authorized("/api/me", body: body, method: "PATCH")
        guard status == 200 || status == 204 else { throw GufyError.from(status: status, body: data, signingIn: false) }
    }
}
