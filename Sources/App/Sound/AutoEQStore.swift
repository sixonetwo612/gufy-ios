import Foundation

// Gets the AutoEQ headphone list and profiles. The list is kept in Caches and fetched again at
// most every 30 days, and only when the search page is opened. With -FakePlex there is no network.
@MainActor
final class AutoEQStore: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var entries: [AutoEQEntry] = []

    private let fake: Bool
    private let session: URLSession
    private let cacheFile: URL

    init(fake: Bool, session: URLSession = .shared, cacheFile: URL? = nil) {
        self.fake = fake
        self.session = session
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.cacheFile = cacheFile ?? caches.appendingPathComponent("autoeq-index.md")
    }

    static let offlineMessage = "Can't reach the headphone list. Check your internet connection and try again."

    // Loads the list (from the cache when it is fresh).
    func load() async {
        if state == .loading { return }
        if fake {
            entries = AutoEQ.fakeEntries
            state = .ready
            return
        }
        state = .loading
        let file = cacheFile
        let cached: (entries: [AutoEQEntry], age: TimeInterval)? = await Task.detached { () -> ([AutoEQEntry], TimeInterval)? in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            let list = AutoEQ.parseIndex(text)
            if list.isEmpty { return nil }
            let modified = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
            return (list, Date().timeIntervalSince(modified ?? .distantPast))
        }.value
        if let cached = cached {
            entries = cached.entries
            if cached.age < Double(AutoEQ.refreshDays) * 86_400 {
                state = .ready
                return
            }
        }
        do {
            let (data, response) = try await session.data(from: AutoEQ.indexURL)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let text = String(decoding: data, as: UTF8.self)
            let list = await Task.detached { AutoEQ.parseIndex(text) }.value
            if list.isEmpty { throw URLError(.cannotParseResponse) }
            try? data.write(to: file, options: .atomic)
            entries = list
            state = .ready
            Log.shared.write("autoeq index loaded count=\(list.count)")
        } catch {
            // An old list is still better than none.
            if entries.isEmpty {
                state = .failed(Self.offlineMessage)
            } else {
                state = .ready
            }
            Log.shared.write("autoeq index failed")
        }
    }

    // Downloads one headphone's profile.
    func profile(for entry: AutoEQEntry) async throws -> AutoEQProfile {
        if fake { return try AutoEQ.parseProfile(AutoEQ.fakeProfileText) }
        guard let url = AutoEQ.profileURL(folder: entry.folder) else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try AutoEQ.parseProfile(String(decoding: data, as: UTF8.self))
    }
}
