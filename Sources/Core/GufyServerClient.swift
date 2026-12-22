import Foundation

// What the server hands back after a sign-in, account creation or refresh.
struct GufySession: Decodable, Equatable {
    struct User: Decodable, Equatable {
        let id: String
        let username: String
    }

    let accessToken: String
    let expiresIn: Int          // seconds, about 900
    let refreshToken: String
    let user: User

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case user
    }
}

// The answer to a transition batch: new rows and resent rows.
struct TransitionsAccepted: Decodable, Equatable {
    let accepted: Int
    let updated: Int
}

// What the server says after taking listens.
struct GufyAccepted: Decodable, Equatable {
    let accepted: Int
    let totalSeconds: Int
    let totalPlays: Int

    enum CodingKeys: String, CodingKey {
        case accepted
        case totalSeconds = "total_seconds"
        case totalPlays = "total_plays"
    }
}

// Everything that can go wrong, with a plain-English line for the page.
// What the masks call can say besides a plain failure (the stem mixer shows each in its own words).
enum MasksFetchError: Error, Equatable {
    case notReady      // 404: no masks for this song and rate yet
    case notAllowed    // 403: the account may not use song analysis
}

// Why a song's parts (stem mixer, lean in) or voice (karaoke) could not be had from the Gufy server, in words for
// the page.
enum SongPartsTrouble {
    static func words(for error: Error) -> String {
        switch error {
        case MasksFetchError.notReady: return "Your Gufy server hasn't analysed this song yet"
        case MasksFetchError.notAllowed, GufyError.notAllowed: return "Your Gufy account can't use song analysis"
        case GufyError.tooManyTries: return "Your Gufy server is too busy. Try again in a minute"
        case GufyError.invalid: return "Your Gufy server refused the request"
        case GufyError.server: return "Your Gufy server had a problem. Try again later"
        case GufyError.signedOut: return "Sign in to your Gufy server in Settings"
        default: return "Can't reach your Gufy server"
        }
    }

    // How long to leave the server alone about this song after `error`, in seconds. Moving a slider asks again
    // each time, so without this a refusal would be asked for over and over.
    static func rest(after error: Error) -> TimeInterval {
        switch error {
        case GufyError.invalid, MasksFetchError.notAllowed, GufyError.notAllowed: return 600
        case MasksFetchError.notReady, GufyError.tooManyTries: return 60
        default: return 10
        }
    }
}

enum GufyError: Error, Equatable, LocalizedError {
    case wrongLogin
    case wrongInviteCode
    case registrationClosed
    case nameTaken
    case invalid(field: String, reason: String)
    case tooManyTries
    case cannotReach
    case signedOut
    case noAddress
    case notAllowed
    case server(Int)

    var errorDescription: String? { message }

    var message: String {
        switch self {
        case .wrongLogin: return "Wrong name or password."
        case .wrongInviteCode: return "That invite code is not right."
        case .registrationClosed: return "This server is not taking new accounts."
        case .nameTaken: return "That name is already taken."
        case .invalid(let field, let reason):
            return field.isEmpty ? "The server says no: \(reason)." : "The server says the \(field) \(reason)."
        case .tooManyTries: return "Too many tries. Wait a minute, then try again."
        case .cannotReach: return "Can't reach your server. Check the address and your connection."
        case .signedOut: return "Your server signed you out. Sign in again."
        case .noAddress: return "Type your server's address first."
        case .notAllowed: return "Your Gufy account can't make blends. Ask the server's owner for the analyse right."
        case .server: return "The server had a problem. Try again later."
        }
    }

    // The HTTP status for the log, or nil when there was none.
    var status: Int? {
        switch self {
        case .wrongLogin: return 401
        case .wrongInviteCode: return 403
        case .registrationClosed: return 503
        case .nameTaken: return 409
        case .invalid: return 422
        case .tooManyTries: return 429
        case .notAllowed: return 403
        case .server(let code): return code
        case .cannotReach, .signedOut, .noAddress: return nil
        }
    }

    // Turns a failed answer into an error. `body` is the server's JSON error, when it sent one.
    static func from(status: Int, body: Data, signingIn: Bool) -> GufyError {
        switch status {
        case 401: return signingIn ? .wrongLogin : .signedOut
        case 403: return .wrongInviteCode
        case 409: return .nameTaken
        case 422, 400:
            let info = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            let reason = info?["message"] as? String ?? "is not allowed"
            return .invalid(field: info?["field"] as? String ?? "", reason: reason)
        case 429: return .tooManyTries
        case 503: return .registrationClosed
        default: return .server(status)
        }
    }
}

// The answer to "what own covers do you have": nothing new, or a new list.
enum OwnMotionIndexAnswer: Equatable {
    case notModified
    case fresh(OwnMotionIndex, etag: String?, raw: Data)
}

// What a settings-backup write came to.
enum SyncWriteResult: Equatable {
    case saved(version: Int)   // 200: the server now holds this version
    case conflict              // 409: the server holds another version than `base`
    case serverTooOld          // 404: the server does not know this kind yet
}

// Where the long-lived refresh token is kept.
protocol GufyTokenStore: AnyObject, Sendable {
    func load() -> String?
    func save(_ token: String)
    func clear()
}

// The real one: the iPhone's Keychain.
final class KeychainTokenStore: GufyTokenStore {
    func load() -> String? { Keychain.get(Keychain.gufyRefreshToken) }
    func save(_ token: String) { Keychain.set(token, for: Keychain.gufyRefreshToken) }
    func clear() { Keychain.delete(Keychain.gufyRefreshToken) }
}

// A store that forgets everything at exit (the demo and the tests).
final class MemoryTokenStore: GufyTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    init(token: String? = nil) { self.token = token }

    func load() -> String? { lock.lock(); defer { lock.unlock() }; return token }
    func save(_ token: String) { lock.lock(); self.token = token; lock.unlock() }
    func clear() { lock.lock(); token = nil; lock.unlock() }
}

// Talks to the user's own Gufy server.
//
// The server's refresh tokens work once: each refresh hands back a new one and the old one dies
// (using an old one again ends the whole sign-in). So this is an actor, the new refresh token is
// saved the moment it arrives, and several calls that need a refresh share a single one.
actor GufyServerClient {
    private let picker: GufyAddressPicker
    private let http: URLSession
    private let tokens: GufyTokenStore
    private let now: @Sendable () -> Date
    // Internal (not private) so the Batch 5b extensions in GufyServerClient+Party.swift / +Lyrics.swift can use it.
    let log: @Sendable (String) -> Void

    private var accessToken: String?
    private var accessExpires = Date.distantPast
    private var refreshing: Task<String, Error>?
    private var onSignedOut: (@Sendable () -> Void)?

    init(picker: GufyAddressPicker, session: URLSession = .shared, tokens: GufyTokenStore,
         now: @escaping @Sendable () -> Date = { Date() },
         log: @escaping @Sendable (String) -> Void = { Log.shared.write($0) }) {
        self.picker = picker
        self.http = session
        self.tokens = tokens
        self.now = now
        self.log = log
    }

    // Called when the server refuses a refresh and the app signs out by itself.
    func setOnSignedOut(_ handler: @escaping @Sendable () -> Void) {
        onSignedOut = handler
    }

    var isSignedIn: Bool { tokens.load() != nil }

    // "Home" or "Away": the address used last.
    func addressName() async -> String? {
        return await picker.lastUsed?.name
    }

    // MARK: sign in, create account, sign out

    func signIn(username: String, password: String) async throws -> GufySession {
        let body = try JSONEncoder().encode(["username": username, "password": password])
        let (status, data) = try await send("/api/auth/login", body: body, bearer: nil)
        guard status == 200 else {
            let error = GufyError.from(status: status, body: data, signingIn: true)
            log("gufy sign-in failed status=\(status)")
            throw error
        }
        let session = try accept(data)
        log("gufy sign-in ok")
        return session
    }

    func register(username: String, password: String, inviteCode: String?) async throws -> GufySession {
        var fields = ["username": username, "password": password]
        if let code = inviteCode, !code.isEmpty { fields["invite_code"] = code }
        let body = try JSONEncoder().encode(fields)
        let (status, data) = try await send("/api/auth/register", body: body, bearer: nil)
        guard status == 201 || status == 200 else {
            let error = GufyError.from(status: status, body: data, signingIn: false)
            log("gufy register failed status=\(status)")
            throw error
        }
        let session = try accept(data)
        log("gufy register ok")
        return session
    }

    // Tells the server (when it can be reached), and always forgets the tokens here.
    func signOut() async {
        if tokens.load() != nil {
            do {
                let token = try await validAccessToken()
                let refresh = tokens.load() ?? ""
                let body = try JSONEncoder().encode(LogoutBody(refreshToken: refresh, everywhere: false))
                let (status, _) = try await send("/api/auth/logout", body: body, bearer: token)
                log("gufy sign-out status=\(status)")
            } catch {
                log("gufy sign-out offline")
            }
        }
        forgetTokens()
    }

    // MARK: listens

    // `withEndings` false leaves out `ended` and `end_position` (an older server refuses them).
    func sendListens(_ listens: [GufyListen], withEndings: Bool = true) async throws -> GufyAccepted {
        let body = try JSONEncoder().encode(ListenBatch(events: listens.map { GufyListenWire($0, withEndings: withEndings) }))
        let (status, data) = try await authorized("/api/stats/listen", body: body)
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let done = try? JSONDecoder().decode(GufyAccepted.self, from: data) else {
            throw GufyError.server(status)
        }
        return done
    }

    // POST /api/automix/transitions {"events":[...]} (1 to 200). Sending an event again is safe.
    // A 404 (the server is not updated yet) throws like any other failure; the caller keeps its queue.
    func sendTransitions(_ events: [AutoMixTransition]) async throws -> TransitionsAccepted {
        let body = try JSONEncoder().encode(TransitionBatch(events: events))
        let (status, data) = try await authorized("/api/automix/transitions", body: body)
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let done = try? JSONDecoder().decode(TransitionsAccepted.self, from: data) else {
            throw GufyError.server(status)
        }
        return done
    }

    // MARK: AutoMix (phase 6 part B)
    //
    // All of these need an account the server lets analyse songs: a 403 throws
    // GufyError.notAllowed (not .wrongInviteCode). Other failures: GufyError.from(status:...).
    // GETs go through the same address choice, token refresh and 401 retry as the POSTs.

    // POST /api/analysis/lookup {"songs":[{"hash":h,"rate":rate}, ...]} (1 to 200 hashes)
    // -> a JSON list of AnalysisKnown. Queues nothing on the server.
    func analysisLookup(hashes: [String], rate: Int) async throws -> [AnalysisKnown] {
        let body = try JSONEncoder().encode(LookupBody(songs: hashes.map { LookupSong(hash: $0, rate: rate) }))
        let (status, data) = try await authorized("/api/analysis/lookup", body: body)
        try checkAutoMix(status, data)
        return try decodeAutoMix([AnalysisKnown].self, from: data, status: status)
    }

    // POST /api/analysis/features {"files":[path, ...]} (1 to 500 Plex file paths) -> the songs the
    // server knows, each with its hash. Unknown songs are left out. Queues nothing on the server.
    func featureHashes(files: [String]) async throws -> [FeatureHash] {
        let body = try JSONEncoder().encode(FeaturesBody(files: files))
        let (status, data) = try await authorized("/api/analysis/features", body: body)
        try checkAutoMix(status, data)
        return try decodeAutoMix(FeaturesAnswer.self, from: data, status: status).songs
    }

    // The same call, but keeps each song's sound (SongTraits) instead of its hash. The answer is keyed by the
    // Plex file path that was asked. Songs the server has not analysed (or could not read) are left out.
    func featureTraits(files: [String]) async throws -> [String: SongTraits] {
        let body = try JSONEncoder().encode(FeaturesBody(files: files))
        let (status, data) = try await authorized("/api/analysis/features", body: body)
        try checkAutoMix(status, data)
        let answer = try decodeAutoMix(FeatureTraitsAnswer.self, from: data, status: status)
        var found: [String: SongTraits] = [:]
        for song in answer.songs {
            if let traits = song.traits { found[song.file] = traits }
        }
        return found
    }

    // POST /api/analysis/request {"hash":h,"rate":rate,"priority":p} -> AnalysisKnown.
    // `priority` is "now" (AutoMix, karaoke: someone is waiting) or "soon".
    func requestAnalysis(hash: String, rate: Int, priority: String = "now") async throws -> AnalysisKnown {
        let body = try JSONEncoder().encode(RequestBody(hash: hash, rate: rate, priority: priority))
        let (status, data) = try await authorized("/api/analysis/request", body: body)
        try checkAutoMix(status, data)
        return try decodeAutoMix(AnalysisKnown.self, from: data, status: status)
    }

    // GET /api/analysis/{hash}/wait?rate=<rate>&timeout=<seconds> -> AnalysisKnown.
    // The server holds it up to `timeout` (it allows 25 at most; ask 20).
    func waitAnalysis(hash: String, rate: Int, timeout: Int = 20) async throws -> AnalysisKnown {
        let path = "/api/analysis/\(hash)/wait?rate=\(rate)&timeout=\(timeout)"
        let (status, data) = try await authorized(path, body: nil, method: "GET")
        try checkAutoMix(status, data)
        return try decodeAutoMix(AnalysisKnown.self, from: data, status: status)
    }

    // POST /api/automix/render with the ask -> AutoMixState.
    func startRender(_ ask: AutoMixAsk) async throws -> AutoMixState {
        let body = try JSONEncoder().encode(ask)
        let (status, data) = try await authorized("/api/automix/render", body: body)
        try checkAutoMix(status, data)
        return try decodeAutoMix(AutoMixState.self, from: data, status: status)
    }

    // GET /api/automix/render/{key}/wait?timeout=<seconds> -> AutoMixState (also "missing").
    func waitRender(key: String, timeout: Int = 20) async throws -> AutoMixState {
        let path = "/api/automix/render/\(key)/wait?timeout=\(timeout)"
        let (status, data) = try await authorized(path, body: nil, method: "GET")
        try checkAutoMix(status, data)
        return try decodeAutoMix(AutoMixState.self, from: data, status: status)
    }

    // GET /api/automix/render/{key}/entry -> the raw gzipped bytes (see AutoMixEntry).
    func renderEntry(key: String) async throws -> Data {
        let (status, data) = try await authorized("/api/automix/render/\(key)/entry", body: nil, method: "GET")
        try checkAutoMix(status, data)
        return data
    }

    // GET /api/automix/render/{key}/audio -> the raw float32 stereo bytes (see BlendWAV).
    // A 404 (not made yet) throws GufyError.server(404).
    func renderAudio(key: String) async throws -> Data {
        let (status, data) = try await authorized("/api/automix/render/\(key)/audio", body: nil, method: "GET")
        try checkAutoMix(status, data)
        return data
    }

    // GET /api/analysis/{hash}/map -> the song's SongMap (tempo, key, sections, energy).
    // 404 (not worked out yet, or an unknown song) -> nil. Other failures as above
    // (403 -> GufyError.notAllowed; a body that is not a SongMap -> GufyError.server(200)).
    func songMap(hash: String) async throws -> SongMap? {
        let (status, data) = try await authorized("/api/analysis/\(hash)/map", body: nil, method: "GET")
        if status == 404 { return nil }
        try checkAutoMix(status, data)
        return try decodeAutoMix(SongMap.self, from: data, status: status)
    }

    // Batch 9e: GET /api/analysis/{hash}/beats -> {"beats": [...], "downbeats": [...]} in seconds,
    // returned sanitized(). 404 -> nil. Other failures as songMap.
    func beats(hash: String) async throws -> BeatGrid? {
        let (status, data) = try await authorized("/api/analysis/\(hash)/beats", body: nil, method: "GET")
        if status == 404 { return nil }
        try checkAutoMix(status, data)
        return try decodeAutoMix(BeatGrid.self, from: data, status: status).sanitized()
    }

    // GET /api/analysis/{hash}/vocals -> the song's voice file (see VoiceFile), about 20 MB.
    // 200 -> .ready(the raw bytes); 409 -> .notYet (the server has the song and has now queued
    // its voice; ask again later); 404 -> .unknown (the server has never seen the song: call
    // requestAnalysis(hash:rate:) first). 403 -> GufyError.notAllowed; others GufyError.from(...).
    func voice(hash: String) async throws -> VoiceFetch {
        let (status, data) = try await authorized("/api/analysis/\(hash)/vocals", body: nil, method: "GET")
        switch status {
        case 200: return .ready(data)
        case 409: return .notYet
        case 404: return .unknown
        default:
            try checkAutoMix(status, data)
            return .unknown
        }
    }

    // The masks for a song at `rate`: the ones made for that rate, else the 48 kHz ones, which the server has for
    // nearly every song (`StemRates.masks` turns them into `rate`). Throws like `masks`.
    func songMasks(hash: String, rate: Int) async throws -> Data {
        do {
            return try await masks(hash: hash, rate: rate)
        } catch MasksFetchError.notReady where rate != 48000 {
            return try await masks(hash: hash, rate: 48000)
        }
    }

    // GET /api/analysis/{hash}/masks/{rate}?from=0&to=4294967295 -> the whole song's masks (a GMB1 file, see
    // MaskFile). The server wants both slice numbers (400 without them) and stops at the song's end by itself, so
    // the largest number it takes means "to the end".
    // 404 -> MasksFetchError.notReady (the server has not made them for this song yet);
    // 403 -> MasksFetchError.notAllowed (the account lacks the analyse right); others GufyError.from(...).
    // The server has 44100, 48000, 88200 and 96000 only: ask for no other rate.
    func masks(hash: String, rate: Int) async throws -> Data {
        let (status, data) = try await authorized("/api/analysis/\(hash)/masks/\(rate)?from=0&to=\(UInt32.max)",
                                                  body: nil, method: "GET")
        switch status {
        case 200: return data
        case 404: throw MasksFetchError.notReady
        case 403: throw MasksFetchError.notAllowed
        default: throw GufyError.from(status: status, body: data, signingIn: false)
        }
    }

    private struct LookupSong: Encodable {
        let hash: String
        let rate: Int
    }

    private struct LookupBody: Encodable {
        let songs: [LookupSong]
    }

    private struct FeaturesBody: Encodable {
        let files: [String]
    }

    private struct RequestBody: Encodable {
        let hash: String
        let rate: Int
        let priority: String
    }

    // Anything but 200 is an error; a 403 here means the account may not analyse songs.
    private func checkAutoMix(_ status: Int, _ data: Data) throws {
        guard status == 200 else {
            if status == 403 { throw GufyError.notAllowed }
            throw GufyError.from(status: status, body: data, signingIn: false)
        }
    }

    private func decodeAutoMix<T: Decodable>(_ type: T.Type, from data: Data, status: Int) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: data) else {
            throw GufyError.server(status)
        }
        return value
    }

    // MARK: settings backup (kind "phone")

    // GET /api/sync/<kind> -> the stored body and its version (header x-gufy-version).
    // 404 -> nil (nothing kept, or a server too old to know the kind). Other failures: GufyError.from(...).
    func syncRead(kind: String) async throws -> (version: Int, body: Data)? {
        let reply = try await authorizedSync("/api/sync/\(kind)", method: "GET", body: nil)
        if reply.status == 404 { return nil }
        guard reply.status == 200 else {
            log("gufy sync read failed status=\(reply.status)")
            throw GufyError.from(status: reply.status, body: reply.data, signingIn: false)
        }
        return (Int(reply.version ?? "") ?? 0, reply.data)
    }

    // PUT /api/sync/<kind>?base=N with the body. 200 -> .saved(version), 409 -> .conflict, 404 -> .serverTooOld.
    func syncWrite(kind: String, base: Int, body: Data) async throws -> SyncWriteResult {
        let reply = try await authorizedSync("/api/sync/\(kind)?base=\(base)", method: "PUT", body: body)
        switch reply.status {
        case 200:
            let info = (try? JSONSerialization.jsonObject(with: reply.data)) as? [String: Any]
            guard let version = info?["version"] as? Int else { throw GufyError.server(200) }
            return .saved(version: version)
        case 409: return .conflict
        case 404: return .serverTooOld
        default:
            log("gufy sync write failed status=\(reply.status)")
            throw GufyError.from(status: reply.status, body: reply.data, signingIn: false)
        }
    }

    private struct SyncReply {
        let status: Int
        let data: Data
        let version: String?
    }

    // Like `authorized`, but for raw bytes, and it also hands back the version header.
    private func authorizedSync(_ path: String, method: String, body: Data?) async throws -> SyncReply {
        let used = try await validAccessToken()
        var reply = try await sendSync(path, method: method, body: body, bearer: used)
        if reply.status == 401 {
            let fresh = try await newerToken(than: used)
            reply = try await sendSync(path, method: method, body: body, bearer: fresh)
        }
        return reply
    }

    private func sendSync(_ path: String, method: String, body: Data?, bearer: String) async throws -> SyncReply {
        guard let choice = await picker.choose() else { throw GufyError.noAddress }
        guard let url = URL(string: choice.base + path) else { throw GufyError.noAddress }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 30
        if body != nil { request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type") }
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await http.data(for: request)
            guard let reply = response as? HTTPURLResponse else { throw GufyError.cannotReach }
            return SyncReply(status: reply.statusCode, data: data, version: reply.value(forHTTPHeaderField: "x-gufy-version"))
        } catch let error as GufyError {
            throw error
        } catch {
            await picker.invalidate()
            throw GufyError.cannotReach
        }
    }

    // MARK: the user's own moving covers

    // GET /api/covers/motion. Send the ETag from last time: 304 -> .notModified. 200 -> the list
    // (already cleaned of bad ids), the new ETag and the raw JSON (so the caller can keep it).
    func motionIndex(etag: String?) async throws -> OwnMotionIndexAnswer {
        var headers: [String: String] = [:]
        if let etag = etag, !etag.isEmpty { headers["If-None-Match"] = etag }
        let (status, data, newTag) = try await authorizedWithTag("/api/covers/motion", headers: headers)
        if status == 304 { return .notModified }
        guard status == 200 else { throw GufyError.from(status: status, body: data, signingIn: false) }
        guard let index = try? JSONDecoder().decode(OwnMotionIndex.self, from: data) else {
            throw GufyError.server(status)
        }
        return .fresh(index, etag: newTag, raw: data)
    }

    // GET /api/covers/motion/{id}/square.mp4 or tall.mp4: saved to `file` (a temporary name the
    // caller chose; the caller moves it into place). 404 and others throw GufyError.server(code).
    func downloadMotionVideo(id: String, tall: Bool, to file: URL) async throws {
        guard OwnMotionIndex.isValidID(id) else { throw GufyError.server(404) }
        let path = "/api/covers/motion/\(id)/\(tall ? "tall" : "square").mp4"
        let used = try await validAccessToken()
        var status = try await sendDownload(path, bearer: used, to: file)
        if status == 401 {
            let fresh = try await newerToken(than: used)
            status = try await sendDownload(path, bearer: fresh, to: file)
        }
        guard status == 200 else {
            try? FileManager.default.removeItem(at: file)
            throw GufyError.from(status: status, body: Data(), signingIn: false)
        }
    }

    // MARK: the owner's art

    // GET /api/art/manifest. Sends the saved ETag; answers 200 (data + new ETag), 304 or 404.
    // Any other status throws.
    func artManifest(etag: String?) async throws -> (status: Int, data: Data, etag: String?) {
        var headers: [String: String] = [:]
        if let etag = etag, !etag.isEmpty { headers["If-None-Match"] = etag }
        let (status, data, newTag) = try await authorizedWithTag("/api/art/manifest", headers: headers)
        guard status == 200 || status == 304 || status == 404 else {
            throw GufyError.from(status: status, body: data, signingIn: false)
        }
        return (status, data, newTag)
    }

    // GET /api/art/blobs/{sha256}: saved to `file` (a temporary name the caller chose; the caller
    // checks the hash and moves it into place). Anything but 200 throws.
    func downloadArtBlob(sha256: String, to file: URL) async throws {
        guard sha256.count == 64, sha256.allSatisfy({ $0.isHexDigit }) else { throw GufyError.server(404) }
        let path = "/api/art/blobs/\(sha256.lowercased())"
        let used = try await validAccessToken()
        var status = try await sendDownload(path, bearer: used, to: file, accept: "*/*")
        if status == 401 {
            let fresh = try await newerToken(than: used)
            status = try await sendDownload(path, bearer: fresh, to: file, accept: "*/*")
        }
        guard status == 200 else {
            try? FileManager.default.removeItem(at: file)
            throw GufyError.from(status: status, body: Data(), signingIn: false)
        }
    }

    // Like `authorized` for a GET, but also hands back the ETag header.
    private func authorizedWithTag(_ path: String, headers: [String: String]) async throws -> (Int, Data, String?) {
        let used = try await validAccessToken()
        var result = try await sendWithTag(path, bearer: used, headers: headers)
        if result.0 == 401 {
            let fresh = try await newerToken(than: used)
            result = try await sendWithTag(path, bearer: fresh, headers: headers)
        }
        return result
    }

    private func sendWithTag(_ path: String, bearer: String, headers: [String: String]) async throws -> (Int, Data, String?) {
        let request = try await makeGet(path, bearer: bearer, headers: headers, accept: "application/json")
        do {
            let (data, response) = try await http.data(for: request)
            guard let reply = response as? HTTPURLResponse else { throw GufyError.cannotReach }
            return (reply.statusCode, data, reply.value(forHTTPHeaderField: "ETag"))
        } catch let error as GufyError {
            throw error
        } catch {
            await picker.invalidate()
            throw GufyError.cannotReach
        }
    }

    // Downloads straight to disk (a video can be large; it is never held in memory).
    private func sendDownload(_ path: String, bearer: String, to file: URL, accept: String = "video/mp4") async throws -> Int {
        var request = try await makeGet(path, bearer: bearer, headers: [:], accept: accept)
        request.timeoutInterval = 120
        do {
            let (temp, response) = try await http.download(for: request)
            guard let reply = response as? HTTPURLResponse else { throw GufyError.cannotReach }
            if reply.statusCode == 200 {
                try? FileManager.default.removeItem(at: file)
                try FileManager.default.moveItem(at: temp, to: file)
            }
            return reply.statusCode
        } catch let error as GufyError {
            throw error
        } catch {
            await picker.invalidate()
            throw GufyError.cannotReach
        }
    }

    private func makeGet(_ path: String, bearer: String, headers: [String: String], accept: String) async throws -> URLRequest {
        guard let choice = await picker.choose() else { throw GufyError.noAddress }
        guard let url = URL(string: choice.base + path) else { throw GufyError.noAddress }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 60
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    // MARK: tokens

    private struct LogoutBody: Encodable {
        let refreshToken: String
        let everywhere: Bool
        enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token", everywhere }
    }

    private struct TransitionBatch: Encodable {
        let events: [AutoMixTransition]
    }

    private struct ListenBatch: Encodable {
        let events: [GufyListenWire]
    }

    // Keeps a good answer: saves the new refresh token FIRST, then the short-lived one.
    private func accept(_ data: Data) throws -> GufySession {
        guard let session = try? JSONDecoder().decode(GufySession.self, from: data) else {
            throw GufyError.server(200)
        }
        tokens.save(session.refreshToken)
        accessToken = session.accessToken
        accessExpires = now().addingTimeInterval(TimeInterval(session.expiresIn))
        return session
    }

    private func forgetTokens() {
        tokens.clear()
        accessToken = nil
        accessExpires = .distantPast
    }

    // A call that needs the access token: refreshes first when it is old, and once more
    // (then tries the call again) when the server says 401.
    // Internal (not private) for the Batch 5b extensions in other files.
    func authorized(_ path: String, body: Data?, method: String = "POST",
                            headers: [String: String] = [:]) async throws -> (Int, Data) {
        let used = try await validAccessToken()
        var result = try await send(path, body: body, bearer: used, method: method, headers: headers)
        if result.0 == 401 {
            let fresh = try await newerToken(than: used)
            result = try await send(path, body: body, bearer: fresh, method: method, headers: headers)
        }
        return result
    }

    // The access token when it is still good for another minute, else a fresh one.
    private func validAccessToken() async throws -> String {
        if let token = accessToken, now() < accessExpires.addingTimeInterval(-60) { return token }
        return try await refresh()
    }

    // After a 401: if another call already got a new token, use that; otherwise refresh.
    private func newerToken(than used: String) async throws -> String {
        if let token = accessToken, token != used { return token }
        return try await refresh()
    }

    // One refresh at a time: callers that arrive meanwhile wait for the same one.
    private func refresh() async throws -> String {
        if let running = refreshing { return try await running.value }
        let task = Task { try await self.doRefresh() }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private func doRefresh() async throws -> String {
        guard let old = tokens.load() else { throw GufyError.signedOut }
        let body = try JSONEncoder().encode(["refresh_token": old])
        let (status, data) = try await send("/api/auth/refresh", body: body, bearer: nil)
        if status == 200 {
            let session = try accept(data)
            log("gufy refresh ok")
            return session.accessToken
        }
        if status == 401 || status == 403 {
            // The server will not take this refresh token any more: this phone is signed out.
            log("gufy refresh refused status=\(status)")
            forgetTokens()
            onSignedOut?()
            throw GufyError.signedOut
        }
        log("gufy refresh failed status=\(status)")
        throw GufyError.from(status: status, body: data, signingIn: false)
    }

    // MARK: the request itself

    // Sends to the chosen address (POST with a JSON body, or GET). When the address does not answer (a connection error)
    // and there is another one, chooses again and tries once more.
    private func send(_ path: String, body: Data?, bearer: String?, method: String = "POST",
                      headers: [String: String] = [:]) async throws -> (Int, Data) {
        var triedAgain = false
        while true {
            guard let choice = await picker.choose() else { throw GufyError.noAddress }
            guard let url = URL(string: choice.base + path) else { throw GufyError.noAddress }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.httpBody = body
            request.timeoutInterval = method == "GET" ? 60 : 30
            if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let token = bearer { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            do {
                let (data, response) = try await http.data(for: request)
                guard let status = (response as? HTTPURLResponse)?.statusCode else { throw GufyError.cannotReach }
                return (status, data)
            } catch let error as GufyError {
                throw error
            } catch {
                if !triedAgain, await picker.hasBoth {
                    triedAgain = true
                    await picker.invalidate()
                    continue
                }
                throw GufyError.cannotReach
            }
        }
    }
}
