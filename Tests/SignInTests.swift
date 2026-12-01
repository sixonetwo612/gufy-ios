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

    func testAuthURLCarriesClientCodeAndForwardURL() throws {
        let client = PlexClient(clientID: "gufy-ios-1234", session: StubURLProtocol.session())
        let url = try XCTUnwrap(client.authURL(code: "abc123XYZ"))
        let text = url.absoluteString
        XCTAssertTrue(text.hasPrefix("https://app.plex.tv/auth#?"))
        XCTAssertTrue(text.contains("clientID=gufy-ios-1234"))
        XCTAssertTrue(text.contains("code=abc123XYZ"))
        XCTAssertTrue(text.contains("forwardUrl=gufy-auth%3A%2F%2Fsigned-in"))
        XCTAssertTrue(text.contains("context%5Bdevice%5D%5Bproduct%5D=Gufy%20Player"))

        let values = try fragmentValues(url)
        XCTAssertEqual(values["clientID"], "gufy-ios-1234")
        XCTAssertEqual(values["code"], "abc123XYZ")
        XCTAssertEqual(values["forwardUrl"], "gufy-auth://signed-in")
        XCTAssertEqual(values["context[device][product]"], "Gufy Player")
        XCTAssertEqual(URL(string: values["forwardUrl"] ?? "")?.scheme, PlexClient.callbackScheme)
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
}
