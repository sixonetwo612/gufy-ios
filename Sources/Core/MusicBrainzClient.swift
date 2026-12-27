import Foundation

// The one way to MusicBrainz (no key), shared by everyone who asks it: one request starts at most every
// 1.1 seconds, and a "busy" answer (503 or 429, common there) is asked again a little later.
// MusicBrainz is told the app's name "Gufy/1.0" and what is in the query, nothing else. Wi-Fi only.
actor MusicBrainzClient {
    static let shared = MusicBrainzClient()

    enum Answer: Sendable, Equatable {
        case data(Data)
        case refused(Int)     // another status; asking again would not help
        case busy             // still busy after all the tries
        case offline          // no answer, or the caller was cancelled (check Task.isCancelled)
    }

    static let spacing: Double = 1.1
    private static let retryWaits: [Double] = [2, 4, 8, 16, 30]
    private static let longestWait: Double = 60

    private let session: URLSession
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Double) async throws -> Void
    private var nextSlot: Double = 0      // the earliest the next request may start

    init(session: URLSession = DeezerClient.makeSession(),
         now: @escaping @Sendable () -> Date = { Date() },
         sleep: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.session = session
        self.now = now
        self.sleep = sleep
    }

    // `path` is like "artist" or "work/<id>".
    func get(_ path: String, _ query: [(String, String)]) async -> Answer {
        guard var parts = URLComponents(string: "https://musicbrainz.org/ws/2/" + path) else { return .refused(0) }
        parts.queryItems = (query + [("fmt", "json")]).map { URLQueryItem(name: $0.0, value: $0.1) }
        // A "+" left as it is would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return .refused(0) }
        var request = URLRequest(url: url)
        request.setValue("Gufy/1.0", forHTTPHeaderField: "User-Agent")

        for attempt in 0...Self.retryWaits.count {
            guard await takeTurn() else { return .offline }
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse else { return .offline }
            if http.statusCode == 200 { return .data(data) }
            guard http.statusCode == 503 || http.statusCode == 429 else { return .refused(http.statusCode) }
            if attempt == Self.retryWaits.count { break }
            let asked = http.value(forHTTPHeaderField: "Retry-After").flatMap { Double($0) } ?? 0
            let wait = max(min(asked, Self.longestWait), Self.retryWaits[attempt])
            do { try await sleep(wait) } catch { return .offline }
        }
        return .busy
    }

    // Books the next free slot and waits for it. False when cancelled.
    private func takeTurn() async -> Bool {
        if Task.isCancelled { return false }
        let time = now().timeIntervalSince1970
        // The clock went back: the old bookings mean nothing.
        if nextSlot - time > Self.longestWait { nextSlot = time }
        let slot = max(time, nextSlot)
        nextSlot = slot + Self.spacing      // booked before the first await, so callers can't share a slot
        if slot > time {
            do { try await sleep(slot - time) } catch { return false }
        }
        return !Task.isCancelled
    }
}
