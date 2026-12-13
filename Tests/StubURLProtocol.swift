import Foundation

// Answers network requests in tests without touching the network.
// Set `handler` to return (HTTP status, body); status -1 fails like an unreachable host.
final class StubURLProtocol: URLProtocol {
    typealias Handler = (URLRequest) -> (Int, String)

    private static let lock = NSLock()
    private static var handler: Handler?
    private static var seen: [URLRequest] = []
    private static var extraHeaders: [String: String] = [:]

    // `headers` are added to every answer (for example an ETag).
    static func reset(headers: [String: String] = [:], _ newHandler: @escaping Handler) {
        lock.lock()
        extraHeaders = headers
        handler = newHandler
        seen = []
        lock.unlock()
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    // A URLSession that sends everything to this stub.
    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        StubURLProtocol.lock.lock()
        let current = StubURLProtocol.handler
        let extra = StubURLProtocol.extraHeaders
        StubURLProtocol.seen.append(request)
        StubURLProtocol.lock.unlock()

        let (status, body) = current?(request) ?? (404, "")
        if status < 0 {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"].merging(extra) { _, new in new })!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
