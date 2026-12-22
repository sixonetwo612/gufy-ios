import XCTest
@testable import GufyPlayer

// A clock the tests can move forward.
final class GufyTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)
    var date: Date {
        get { lock.lock(); defer { lock.unlock() }; return current }
        set { lock.lock(); current = newValue; lock.unlock() }
    }
}

final class GufyServerClientTests: XCTestCase {
    private let home = "http://192.168.1.10:6612"
    private let away = "https://gufy.example.com"

    // A made-up session answer. The numbers make the tokens different each time.
    private func sessionJSON(access: String, refresh: String, name: String = "sam") -> String {
        return """
        {"access_token":"\(access)","token_type":"Bearer","expires_in":900,"refresh_token":"\(refresh)",
         "user":{"id":"7b1d2f3a-0000-4000-8000-000000000001","username":"\(name)"}}
        """
    }

    private func acceptedJSON(_ count: Int = 1) -> String {
        return "{\"accepted\":\(count),\"total_seconds\":200,\"total_plays\":\(count)}"
    }

    private func body(_ request: URLRequest) -> [String: Any] {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var bytes = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                bytes.append(buffer, count: read)
            }
            stream.close()
            data = bytes
        }
        guard let data = data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json
    }

    private func makeClient(home: String? = nil, away: String = "", tokens: MemoryTokenStore = MemoryTokenStore(),
                            clock: GufyTestClock = GufyTestClock()) -> GufyServerClient {
        let defaults = UserDefaults(suiteName: "gufy-client-tests-\(UUID().uuidString)")!
        let store = GufyAddressStore(defaults: defaults)
        store.home = home ?? self.home
        store.away = away
        let session = StubURLProtocol.session()
        let picker = GufyAddressPicker(store: store, session: session, log: { _ in })
        return GufyServerClient(picker: picker, session: session, tokens: tokens,
                                now: { clock.date }, log: { _ in })
    }

    private func paths() -> [String] {
        return StubURLProtocol.requests.compactMap { $0.url?.path }
    }

    private let oneListen = [GufyListen(id: "id-1", title: "T", artist: "A", album: nil, seconds: 60, playedAt: 1_799_999_000)]

    // MARK: sign in and account creation

    func testSignInSendsNameAndPasswordAndKeepsTheTokens() async throws {
        StubURLProtocol.reset { _ in (200, self.sessionJSON(access: "a1", refresh: "r1")) }
        let tokens = MemoryTokenStore()
        let client = makeClient(tokens: tokens)
        let session = try await client.signIn(username: "sam", password: "pw")
        XCTAssertEqual(session.user.username, "sam")
        XCTAssertEqual(session.accessToken, "a1")
        XCTAssertEqual(session.expiresIn, 900)
        XCTAssertEqual(tokens.load(), "r1")
        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.url?.absoluteString, home + "/api/auth/login")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let sent = body(request) as? [String: String]
        XCTAssertEqual(sent, ["username": "sam", "password": "pw"])
    }

    func testRegisterSendsTheInviteCodeOnlyWhenGiven() async throws {
        StubURLProtocol.reset { _ in (201, self.sessionJSON(access: "a1", refresh: "r1")) }
        let client = makeClient()
        _ = try await client.register(username: "sam", password: "pw", inviteCode: "code")
        _ = try await client.register(username: "sam", password: "pw", inviteCode: nil)
        let requests = StubURLProtocol.requests
        XCTAssertEqual(requests.first?.url?.path, "/api/auth/register")
        XCTAssertEqual(body(requests[0]) as? [String: String], ["username": "sam", "password": "pw", "invite_code": "code"])
        XCTAssertEqual(body(requests[1]) as? [String: String], ["username": "sam", "password": "pw"])
    }

    func testSignInErrorsReadInPlainEnglish() async {
        StubURLProtocol.reset { _ in (401, "{\"error\":\"unauthorized\",\"message\":\"sign in again\"}") }
        let client = makeClient()
        do {
            _ = try await client.signIn(username: "sam", password: "bad")
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? GufyError, .wrongLogin)
        }
    }

    func testRegisterErrorsAreMapped() async {
        let cases: [(Int, String, GufyError)] = [
            (403, "{\"error\":\"forbidden\",\"message\":\"not allowed\"}", .wrongInviteCode),
            (503, "{\"error\":\"unavailable\",\"message\":\"registration is closed on this server\"}", .registrationClosed),
            (409, "{\"error\":\"conflict\",\"message\":\"that name is taken\"}", .nameTaken),
            (422, "{\"error\":\"invalid\",\"message\":\"must not be the username\",\"field\":\"password\"}",
             .invalid(field: "password", reason: "must not be the username")),
            (429, "{\"error\":\"rate_limited\",\"message\":\"slow down\"}", .tooManyTries),
            (500, "", .server(500)),
        ]
        for (status, text, expected) in cases {
            StubURLProtocol.reset { _ in (status, text) }
            let client = makeClient()
            do {
                _ = try await client.register(username: "sam", password: "pw", inviteCode: "x")
                XCTFail("should fail for \(status)")
            } catch {
                XCTAssertEqual(error as? GufyError, expected, "status \(status)")
            }
        }
    }

    func testAServerThatCannotBeReachedGivesCannotReach() async {
        StubURLProtocol.reset { _ in (-1, "") }
        let client = makeClient()
        do {
            _ = try await client.signIn(username: "sam", password: "pw")
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? GufyError, .cannotReach)
        }
    }

    func testNoAddressMeansNothingIsSent() async {
        StubURLProtocol.reset { _ in (200, "") }
        let client = makeClient(home: "")
        do {
            _ = try await client.signIn(username: "sam", password: "pw")
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? GufyError, .noAddress)
        }
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    // MARK: listens and tokens

    func testListenBodyHasExactlyTheServersKeysAndABearerHeader() async throws {
        StubURLProtocol.reset { request in
            request.url?.path == "/api/auth/login" ? (200, self.sessionJSON(access: "a1", refresh: "r1")) : (200, self.acceptedJSON())
        }
        let client = makeClient()
        _ = try await client.signIn(username: "sam", password: "pw")
        let done = try await client.sendListens(oneListen)
        XCTAssertEqual(done, GufyAccepted(accepted: 1, totalSeconds: 200, totalPlays: 1))
        let request = try XCTUnwrap(StubURLProtocol.requests.last)
        XCTAssertEqual(request.url?.path, "/api/stats/listen")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer a1")
        let json = body(request)
        XCTAssertEqual(Set(json.keys), ["events"])
        let events = try XCTUnwrap(json["events"] as? [[String: Any]])
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(Set(events[0].keys), ["id", "title", "artist", "seconds", "played_at"])
        XCTAssertEqual(events[0]["id"] as? String, "id-1")
        XCTAssertEqual(events[0]["played_at"] as? Int, 1_799_999_000)
    }

    func testA401RefreshesOnceAndRetriesTheCall() async throws {
        let tokens = MemoryTokenStore()
        StubURLProtocol.reset { request in
            let auth = request.value(forHTTPHeaderField: "Authorization")
            switch request.url?.path {
            case "/api/auth/login": return (200, self.sessionJSON(access: "old", refresh: "r1"))
            case "/api/auth/refresh": return (200, self.sessionJSON(access: "new", refresh: "r2"))
            default: return auth == "Bearer new" ? (200, self.acceptedJSON()) : (401, "")
            }
        }
        let client = makeClient(tokens: tokens)
        _ = try await client.signIn(username: "sam", password: "pw")
        let done = try await client.sendListens(oneListen)
        XCTAssertEqual(done.accepted, 1)
        XCTAssertEqual(paths(), ["/api/auth/login", "/api/stats/listen", "/api/auth/refresh", "/api/stats/listen"])
        // The refresh sent the old token, and the new one was saved.
        XCTAssertEqual(body(StubURLProtocol.requests[2]) as? [String: String], ["refresh_token": "r1"])
        XCTAssertEqual(tokens.load(), "r2")
    }

    func testASecond401IsNotRetriedAgain() async throws {
        StubURLProtocol.reset { request in
            switch request.url?.path {
            case "/api/auth/login": return (200, self.sessionJSON(access: "old", refresh: "r1"))
            case "/api/auth/refresh": return (200, self.sessionJSON(access: "new", refresh: "r2"))
            default: return (401, "")
            }
        }
        let client = makeClient()
        _ = try await client.signIn(username: "sam", password: "pw")
        do {
            _ = try await client.sendListens(oneListen)
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? GufyError, .signedOut)
        }
        XCTAssertEqual(paths().filter { $0 == "/api/stats/listen" }.count, 2)
        XCTAssertEqual(paths().filter { $0 == "/api/auth/refresh" }.count, 1)
    }

    func testAnOldAccessTokenIsRefreshedBeforeTheCall() async throws {
        let clock = GufyTestClock()
        StubURLProtocol.reset { request in
            switch request.url?.path {
            case "/api/auth/login": return (200, self.sessionJSON(access: "a1", refresh: "r1"))
            case "/api/auth/refresh": return (200, self.sessionJSON(access: "a2", refresh: "r2"))
            default: return (200, self.acceptedJSON())
            }
        }
        let client = makeClient(clock: clock)
        _ = try await client.signIn(username: "sam", password: "pw")
        _ = try await client.sendListens(oneListen)
        XCTAssertEqual(paths(), ["/api/auth/login", "/api/stats/listen"], "still fresh: no refresh")
        clock.date = clock.date.addingTimeInterval(870)      // within a minute of running out
        _ = try await client.sendListens(oneListen)
        XCTAssertEqual(paths().suffix(2), ["/api/auth/refresh", "/api/stats/listen"])
        XCTAssertEqual(StubURLProtocol.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer a2")
    }

    func testTwoCallsAtOnceShareOneRefresh() async throws {
        let tokens = MemoryTokenStore(token: "r1")
        StubURLProtocol.reset { request in
            switch request.url?.path {
            case "/api/auth/refresh": return (200, self.sessionJSON(access: "a2", refresh: "r2"))
            default: return (200, self.acceptedJSON())
            }
        }
        let client = makeClient(tokens: tokens)
        let batch = oneListen
        async let first = client.sendListens(batch)
        async let second = client.sendListens(batch)
        _ = try await (first, second)
        XCTAssertEqual(paths().filter { $0 == "/api/auth/refresh" }.count, 1)
        XCTAssertEqual(paths().filter { $0 == "/api/stats/listen" }.count, 2)
        XCTAssertEqual(tokens.load(), "r2")
    }

    func testARefusedRefreshSignsOutAndClearsTheToken() async throws {
        let tokens = MemoryTokenStore()
        StubURLProtocol.reset { request in
            switch request.url?.path {
            case "/api/auth/login": return (200, self.sessionJSON(access: "old", refresh: "r1"))
            case "/api/auth/refresh": return (401, "{\"error\":\"unauthorized\",\"message\":\"sign in again\"}")
            default: return (401, "")
            }
        }
        let client = makeClient(tokens: tokens)
        let told = Flag()
        await client.setOnSignedOut { told.value = true }
        _ = try await client.signIn(username: "sam", password: "pw")
        do {
            _ = try await client.sendListens(oneListen)
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? GufyError, .signedOut)
        }
        XCTAssertNil(tokens.load())
        XCTAssertTrue(told.value)
        let still = await client.isSignedIn
        XCTAssertFalse(still)
    }

    func testARefreshThatCannotBeReachedKeepsTheSignIn() async throws {
        let tokens = MemoryTokenStore(token: "r1")
        StubURLProtocol.reset { _ in (-1, "") }
        let client = makeClient(tokens: tokens)
        do {
            _ = try await client.sendListens(oneListen)
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? GufyError, .cannotReach)
        }
        XCTAssertEqual(tokens.load(), "r1")
    }

    // MARK: addresses

    func testAConnectionErrorPicksTheAddressAgainOnce() async throws {
        let homeDown = Flag()
        StubURLProtocol.reset { request in
            let onHome = request.url?.host == "192.168.1.10"
            if onHome && homeDown.value { return (-1, "") }
            if request.url?.path == "/api/auth/login" { return (200, self.sessionJSON(access: "a1", refresh: "r1")) }
            return (200, self.acceptedJSON())
        }
        let client = makeClient(away: away)
        _ = try await client.signIn(username: "sam", password: "pw")
        var name = await client.addressName()
        XCTAssertEqual(name, "Home")
        homeDown.value = true       // the phone left home
        _ = try await client.sendListens(oneListen)
        name = await client.addressName()
        XCTAssertEqual(name, "Away")
        XCTAssertEqual(StubURLProtocol.requests.last?.url?.host, "gufy.example.com")
    }

    // MARK: signing out

    func testSignOutTellsTheServerAndForgetsTheToken() async throws {
        let tokens = MemoryTokenStore()
        StubURLProtocol.reset { request in
            request.url?.path == "/api/auth/login" ? (200, self.sessionJSON(access: "a1", refresh: "r1")) : (204, "")
        }
        let client = makeClient(tokens: tokens)
        _ = try await client.signIn(username: "sam", password: "pw")
        await client.signOut()
        let request = try XCTUnwrap(StubURLProtocol.requests.last)
        XCTAssertEqual(request.url?.path, "/api/auth/logout")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer a1")
        let json = body(request)
        XCTAssertEqual(json["refresh_token"] as? String, "r1")
        XCTAssertEqual(json["everywhere"] as? Bool, false)
        XCTAssertNil(tokens.load())
    }

    func testSignOutForgetsTheTokenEvenWhenTheServerIsUnreachable() async throws {
        let tokens = MemoryTokenStore()
        StubURLProtocol.reset { request in
            request.url?.path == "/api/auth/login" ? (200, self.sessionJSON(access: "a1", refresh: "r1")) : (-1, "")
        }
        let client = makeClient(tokens: tokens)
        _ = try await client.signIn(username: "sam", password: "pw")
        await client.signOut()
        XCTAssertNil(tokens.load())
        let signedIn = await client.isSignedIn
        XCTAssertFalse(signedIn)
    }

    // MARK: transitions

    private func oneTransition() -> AutoMixTransition {
        return AutoMixTransition(
            id: "00000000-0000-4000-8000-000000000001", device: "gufy-ios-test", app: "ios", at: 1_799_999_000,
            fromSong: "0123456789abcdef0123456789abcdef", toSong: "fedcba9876543210fedcba9876543210", planId: nil,
            engine: "ios-1", preset: nil, kind: "cut", bars: nil, seconds: 0, tempoChange: nil, keyRelation: nil,
            confidence: nil, fallback: false, source: "device", route: nil, context: "other", shuffle: false,
            outcome: .pending, thumb: nil, skipAfter: nil, noLearn: false)
    }

    func testSendTransitionsPostsTheEventsWithTheBearer() async throws {
        StubURLProtocol.reset { request in
            request.url?.path == "/api/auth/login" ? (200, self.sessionJSON(access: "a1", refresh: "r1"))
                                                    : (200, "{\"accepted\":1,\"updated\":2}")
        }
        let client = makeClient()
        _ = try await client.signIn(username: "sam", password: "pw")
        let done = try await client.sendTransitions([oneTransition()])
        XCTAssertEqual(done, TransitionsAccepted(accepted: 1, updated: 2))
        let request = try XCTUnwrap(StubURLProtocol.requests.last)
        XCTAssertEqual(request.url?.path, "/api/automix/transitions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer a1")
        let json = body(request)
        XCTAssertEqual(Set(json.keys), ["events"])
        let events = try XCTUnwrap(json["events"] as? [[String: Any]])
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0]["id"] as? String, "00000000-0000-4000-8000-000000000001")
        XCTAssertEqual(events[0]["from_song"] as? String, "0123456789abcdef0123456789abcdef")
    }

    func testSendTransitionsThrowsANotInvalidErrorOn404() async throws {
        StubURLProtocol.reset { request in
            request.url?.path == "/api/auth/login" ? (200, self.sessionJSON(access: "a1", refresh: "r1")) : (404, "")
        }
        let client = makeClient()
        _ = try await client.signIn(username: "sam", password: "pw")
        do {
            _ = try await client.sendTransitions([oneTransition()])
            XCTFail("should fail")
        } catch let error as GufyError {
            XCTAssertEqual(error, .server(404))
        }
    }

    func testSendTransitionsMapsA400ToInvalid() async throws {
        StubURLProtocol.reset { request in
            request.url?.path == "/api/auth/login" ? (200, self.sessionJSON(access: "a1", refresh: "r1"))
                                                    : (400, "{\"field\":\"events\",\"message\":\"bad\"}")
        }
        let client = makeClient()
        _ = try await client.signIn(username: "sam", password: "pw")
        do {
            _ = try await client.sendTransitions([oneTransition()])
            XCTFail("should fail")
        } catch let error as GufyError {
            guard case .invalid = error else { return XCTFail("expected invalid, got \(error)") }
        }
    }
}
