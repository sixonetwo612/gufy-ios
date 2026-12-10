import Foundation

// Batch 9c: friends on the Gufy server. Wire types for gufy_server's src/social/activity.rs, src/social/blend.rs and
// src/together.rs, and the three services the app talks to (the real client, or a fake with -FakeFriends).
// The server rejects unknown fields in request bodies (deny_unknown_fields): send exactly the fields named here.
// Answers may hold more fields than these types; JSONDecoder ignores the extra ones.

/// One account this user follows. The username is the key (the server sends no ids). 3-32 chars, [A-Za-z0-9_.-].
struct FriendName: Codable, Equatable, Hashable {
    var username: String
}

/// What someone plays (the server's NowPlaying). Sent with PUT /api/social/presence and read back in activity.
/// title and artist 1-200 chars; album 0-200 (omit when empty); startedAt unix seconds (within the last day);
/// duration seconds 1-21600.
struct FriendPlaying: Codable, Equatable {
    var title: String
    var artist: String
    var album: String?
    var startedAt: Int64?
    var duration: Int?

    enum CodingKeys: String, CodingKey {
        case title, artist, album, duration
        case startedAt = "started_at"
    }

    // Leaves out the optional fields when nil (the server would reject album "" only by length, but nil is cleaner).
    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(title, forKey: .title)
        try box.encode(artist, forKey: .artist)
        try box.encodeIfPresent(album, forKey: .album)
        try box.encodeIfPresent(startedAt, forKey: .startedAt)
        try box.encodeIfPresent(duration, forKey: .duration)
    }
}

/// One line of GET /api/social/activity (a bare JSON array): a followed user playing now. `at` is unix seconds.
struct FriendActivity: Codable, Equatable {
    var user: String
    var playing: FriendPlaying?
    var at: Int64
}

/// A friend as the Friends shelf shows it: followed, and what they play now (nil = nothing in the last 2 minutes).
struct FriendRow: Equatable, Identifiable {
    var username: String
    var playing: FriendPlaying?
    var id: String { username.lowercased() }
}

// MARK: - Blends

struct BlendMember: Codable, Equatable, Hashable {
    var username: String
    var joined: Bool
}

/// GET /api/blends lists these; POST /api/blends answers one. `joined` = this user joined; false = an invite.
struct BlendSummary: Codable, Equatable, Identifiable {
    var id: String
    var members: [BlendMember]
    var joined: Bool
    var invitedBy: String?
    var createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, members, joined
        case invitedBy = "invited_by"
        case createdAt = "created_at"
    }
}

/// One song of a blend mix: text only (no Plex ids), `from` = whose taste brought it.
struct BlendMixSong: Codable, Equatable, Hashable {
    var title: String
    var artist: String
    var album: String
    var from: [String]
}

/// GET /api/blends/{id}: the server makes a new one each UTC day (`day` "YYYY-MM-DD") or when someone joins or leaves.
/// Up to 50 songs. tasteMatch 0-100, nil until two have joined.
struct BlendMix: Codable, Equatable {
    var id: String
    var day: String
    var members: [BlendMember]
    var tasteMatch: Int?
    var togetherSong: BlendMixSong?
    var togetherArtist: String?
    var songs: [BlendMixSong]

    enum CodingKeys: String, CodingKey {
        case id, day, members, songs
        case tasteMatch = "taste_match"
        case togetherSong = "together_song"
        case togetherArtist = "together_artist"
    }
}

// MARK: - Listen along

/// The six reactions the server takes (together.rs REACTIONS), sent as the `text` of a "react" line.
enum Reaction: String, Codable, CaseIterable, Identifiable {
    case fire, love, laugh, clap, wow, sad
    var id: String { rawValue }
    var emoji: String {
        switch self {
        case .fire: return "🔥"
        case .love: return "❤️"
        case .laugh: return "😂"
        case .clap: return "👏"
        case .wow: return "😮"
        case .sad: return "😢"
        }
    }
}

/// One message line of a together session. kind is "chat", "react" or "suggest"; for "react" the text is a Reaction raw value.
/// id is the sequence number used with ?since=. atMs is server time (ms since 1970).
struct TogetherLine: Codable, Equatable, Identifiable {
    var id: Int
    var from: String
    var kind: String
    var text: String
    var song: PartySong?
    var atMs: Int64

    enum CodingKeys: String, CodingKey {
        case id, from, kind, text, song
        case atMs = "at_ms"
    }
}

/// GET or PUT /api/together/{code}?since=N: the session as the server sees it now.
/// The host's position at server time T is positionMs + (T - atMs) while playing (see ListenAlongMath).
struct TogetherSeen: Codable, Equatable {
    var code: String
    var hostName: String
    var song: PartySong?
    var positionMs: Int
    var playing: Bool
    var atMs: Int64
    var version: Int
    var serverMs: Int64
    var members: [String]
    var hosting: Bool
    var messages: [TogetherLine]

    enum CodingKeys: String, CodingKey {
        case code, song, playing, version, members, hosting, messages
        case hostName = "host_name"
        case positionMs = "position_ms"
        case atMs = "at_ms"
        case serverMs = "server_ms"
    }
}

/// A listen-along link: gufy://listen/ABC234 (any case, optional trailing slash). The code rules are the party's
/// (PartyLink.code(_:): 6 chars, no 0/O/1/I, uppercased).
enum ListenLink {
    static func code(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "gufy", url.host?.lowercased() == "listen" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 1 else { return nil }
        return PartyLink.code(parts[0])
    }

    static func url(code: String) -> URL {
        URL(string: "gufy://listen/\(code)")!
    }
}

// MARK: - Services

/// Follows and now playing (B1). Usernames are sent as typed; the server matches them case-blind.
protocol FriendsService: AnyObject {
    /// GET /api/social/following.
    func following() async throws -> [FriendName]
    /// POST /api/social/follow {"username"}. 404 -> GufyError.server(404) (no such user); 422 (self) -> .invalid.
    func follow(username: String) async throws
    /// DELETE /api/social/follow/{username}. Idempotent.
    func unfollow(username: String) async throws
    /// GET /api/social/activity: followed users playing now.
    func friendsActivity() async throws -> [FriendActivity]
    /// PUT /api/social/presence {"playing": FriendPlaying | null}. Returns the answer's "shared" (false = sharing is off).
    func sendPresence(_ playing: FriendPlaying?) async throws -> Bool
    /// PATCH /api/me {"share_activity": on}.
    func setShareActivity(_ on: Bool) async throws
}

/// Listening together (B2). Start, update and end are the party's calls (PartyService, GufyServerClient+Party.swift), reused.
protocol ListenAlongService: PartyService {
    /// GET /api/together/{code}?since=N. nil when the session is gone (404).
    func togetherLook(code: String, since: Int) async throws -> TogetherSeen?
    /// POST /api/together/{code}/messages {"kind":"react","text": reaction.rawValue}.
    func togetherReact(code: String, reaction: Reaction) async throws
}

/// Blends (B3).
protocol BlendService: AnyObject {
    /// GET /api/blends (joined ones and invites).
    func blends() async throws -> [BlendSummary]
    /// POST /api/blends {"usernames": [...]} (1-9 friends; they get an invite). 201 + the summary.
    func createBlend(usernames: [String]) async throws -> BlendSummary
    /// POST /api/blends/{id}/join (accept an invite). 204.
    func joinBlend(id: String) async throws
    /// DELETE /api/blends/{id}/me (leave or decline). 204.
    func leaveBlend(id: String) async throws
    /// GET /api/blends/{id}.
    func blendMix(id: String) async throws -> BlendMix
}

extension Notification.Name {
    /// Settings > Friends > "Share what I'm playing" changed. object: the new Bool. FriendsModel sends PATCH /api/me.
    static let friendsShareChanged = Notification.Name("gufy.friendsShareChanged")
}
