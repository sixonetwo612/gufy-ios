import XCTest
@testable import GufyPlayer

final class SignInTests: XCTestCase {
    // The part after "#?" read as a query, with every value decoded.
    private func fragmentValues(_ url: URL) throws -> [String: String] {
        let text = url.absoluteString
        let range = try XCTUnwrap(text.range(of: "#?"))
        let parts = try XCTUnwrap(URLComponents(string: "https://example.invalid/?" + text[range.upperBound...]))
        var values: [String: String] = [:]
        for item in parts.queryItems ?? [] {
            values[item.name] = item.value
        }
        return values
    }

    // Exactly the desktop player's address, and no forwardUrl (it sent phones to Plex's home page).
    func testAuthURLMatchesTheDesktopShape() throws {
        let client = PlexClient(clientID: "gufy-ios-1234", session: StubURLProtocol.session())
        let url = try XCTUnwrap(client.authURL(code: "abc123XYZ"))
        XCTAssertEqual(url.absoluteString,
                       "https://app.plex.tv/auth#?clientID=gufy-ios-1234&code=abc123XYZ"
                       + "&context%5Bdevice%5D%5Bproduct%5D=Gufy%20Player")
        XCTAssertFalse(url.absoluteString.lowercased().contains("forward"))

        let values = try fragmentValues(url)
        XCTAssertEqual(values["clientID"], "gufy-ios-1234")
        XCTAssertEqual(values["code"], "abc123XYZ")
        XCTAssertEqual(values["context[device][product]"], "Gufy Player")
        XCTAssertEqual(values.count, 3)
    }

    func testPinRequestURLs() {
        XCTAssertEqual(PlexClient.pinRequestURL(kind: .strong).absoluteString, "https://plex.tv/api/v2/pins?strong=true")
        XCTAssertEqual(PlexClient.pinRequestURL(kind: .code).absoluteString, "https://plex.tv/api/v2/pins")
        XCTAssertEqual(PlexClient.linkURL.absoluteString, "https://plex.tv/link")
    }

    // The short-code PIN is asked for with a POST and without strong=true.
    func testStartPinOfTheShortKind() async throws {
        StubURLProtocol.reset { _ in (201, #"{"id": 9, "code": "PG2V"}"#) }
        let client = PlexClient(clientID: "same-id", session: StubURLProtocol.session(), retryDelay: 0.01)
        let pin = try await client.startPin(kind: .code)
        XCTAssertEqual(pin, PlexPin(id: 9, code: "PG2V"))
        let request = try XCTUnwrap(StubURLProtocol.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://plex.tv/api/v2/pins")
    }

    func testAuthURLEncodesOddCharacters() throws {
        let client = PlexClient(clientID: "id with space&x=1", session: StubURLProtocol.session())
        let url = try XCTUnwrap(client.authURL(code: "a+b/c"))
        XCTAssertTrue(url.absoluteString.contains("clientID=id%20with%20space%26x%3D1"))
        XCTAssertTrue(url.absoluteString.contains("code=a%2Bb%2Fc"))
        let values = try fragmentValues(url)
        XCTAssertEqual(values["clientID"], "id with space&x=1")
    }

    // plex.tv only hands the token to the same app id that asked for the PIN.
    func testStartAndPollSendTheSameClientHeaders() async throws {
        StubURLProtocol.reset { request in
            if request.httpMethod == "POST" {
                return (201, #"{"id": 42, "code": "abcd"}"#)
            }
            return (200, #"{"id": 42, "code": "abcd", "authToken": "fake-account-token"}"#)
        }
        let client = PlexClient(clientID: "same-id", session: StubURLProtocol.session(), retryDelay: 0.01)
        let pin = try await client.startPin()
        XCTAssertEqual(pin, PlexPin(id: 42, code: "abcd"))
        let token = try await client.pollPin(id: 42)
        XCTAssertEqual(token, "fake-account-token")

        let requests = StubURLProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[1].url?.path, "/api/v2/pins/42")
        for name in ["X-Plex-Client-Identifier", "X-Plex-Product", "X-Plex-Platform", "X-Plex-Device"] {
            XCTAssertEqual(requests[0].value(forHTTPHeaderField: name), requests[1].value(forHTTPHeaderField: name), name)
        }
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "X-Plex-Client-Identifier"), "same-id")
    }

    func testPollWhileWaitingIsNil() async throws {
        StubURLProtocol.reset { _ in (200, #"{"id": 42, "code": "abcd", "authToken": null}"#) }
        let client = PlexClient(clientID: "same-id", session: StubURLProtocol.session(), retryDelay: 0.01)
        let token = try await client.pollPin(id: 42)
        XCTAssertNil(token)
    }

    func testPollOfAnUnknownPinReportsTheStatus() async {
        StubURLProtocol.reset { _ in (404, "{}") }
        let client = PlexClient(clientID: "same-id", session: StubURLProtocol.session(), retryDelay: 0.01)
        do {
            _ = try await client.pollPin(id: 42)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? PlexError)?.status, 404)
        }
    }

    // MARK: saved PIN

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testPendingPinExpiresAfterFifteenMinutes() {
        let pin = PendingPin(id: 1, code: "abcd", created: start)
        XCTAssertFalse(pin.isExpired(now: start))
        XCTAssertFalse(pin.isExpired(now: start.addingTimeInterval(14 * 60 + 59)))
        XCTAssertTrue(pin.isExpired(now: start.addingTimeInterval(15 * 60)))
        XCTAssertTrue(pin.isExpired(now: start.addingTimeInterval(3600)))
        // A creation time far in the future (clock changed) is not trusted.
        XCTAssertTrue(pin.isExpired(now: start.addingTimeInterval(-3600)))
    }

    func testPendingPinIsSavedAndDroppedOnceExpired() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "gufy-tests-pending-pin"))
        defaults.removePersistentDomain(forName: "gufy-tests-pending-pin")
        let pin = PendingPin(id: 7, code: "wxyz", created: start)

        XCTAssertNil(PendingPin.load(from: defaults, now: start))
        pin.save(to: defaults)
        XCTAssertEqual(PendingPin.load(from: defaults, now: start.addingTimeInterval(60)), pin)
        // Still there after loading once.
        XCTAssertEqual(PendingPin.load(from: defaults, now: start.addingTimeInterval(120)), pin)
        // Too old: not returned, and deleted.
        XCTAssertNil(PendingPin.load(from: defaults, now: start.addingTimeInterval(16 * 60)))
        XCTAssertNil(defaults.data(forKey: PendingPin.defaultsKey))

        pin.save(to: defaults)
        PendingPin.clear(from: defaults)
        XCTAssertNil(PendingPin.load(from: defaults, now: start))
    }

    func testPendingPinKindRoundTrips() throws {
        for kind in [PinKind.strong, PinKind.code] {
            let pin = PendingPin(id: 3, code: "K7QD", created: start, kind: kind)
            let data = try JSONEncoder().encode(pin)
            let back = try JSONDecoder().decode(PendingPin.self, from: data)
            XCTAssertEqual(back, pin)
            XCTAssertEqual(back.kind, kind)
        }
        // The default kind is the strong one.
        XCTAssertEqual(PendingPin(id: 3, code: "x", created: start).kind, .strong)
    }

    // A PIN saved by an older build has no kind: it was a strong one.
    func testPendingPinWithoutKindReadsAsStrong() throws {
        let old = PendingPin(id: 5, code: "abcd", created: start, kind: .strong)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        object.removeValue(forKey: "kind")
        let data = try JSONSerialization.data(withJSONObject: object)
        let back = try JSONDecoder().decode(PendingPin.self, from: data)
        XCTAssertEqual(back.kind, .strong)
        XCTAssertEqual(back.id, 5)
    }
}
