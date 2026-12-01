import Foundation

// The addresses of the user's own Gufy server, typed by hand in Settings.
// "Home" may be plain http on the local network; "Away" must be https.
enum GufyAddress {
    // Cleans up a typed address: trims it, adds the scheme when it is missing and drops the
    // trailing slash. Returns nil when it is blank or cannot be an address.
    // `defaultScheme` is what to add when the user typed none ("http" for Home, "https" for Away).
    static func normalize(_ raw: String, defaultScheme: String = "http") -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if text.contains(where: { $0.isWhitespace }) { return nil }
        if !text.contains("://") { text = defaultScheme + "://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty else { return nil }
        // Only the scheme, host, port and an optional folder: no query or fragment.
        if parts.query != nil || parts.fragment != nil { return nil }
        // The scheme is not case sensitive; keep the rest as typed.
        return scheme + String(text.dropFirst(scheme.count))
    }

    // The Home address (http or https), or nil when blank or invalid.
    static func normalizeHome(_ raw: String) -> String? {
        return normalize(raw, defaultScheme: "http")
    }

    // The Away address: https only, so it is safe on any network.
    static func normalizeAway(_ raw: String) -> String? {
        guard let text = normalize(raw, defaultScheme: "https") else { return nil }
        return text.hasPrefix("https://") ? text : nil
    }
}

// Reads and saves the two addresses in UserDefaults.
final class GufyAddressStore: @unchecked Sendable {
    static let homeKey = "gufyHomeAddress"
    static let awayKey = "gufyAwayAddress"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // Both are saved already cleaned up; "" means not set.
    var home: String {
        get { defaults.string(forKey: Self.homeKey) ?? "" }
        set { save(newValue, key: Self.homeKey) }
    }

    var away: String {
        get { defaults.string(forKey: Self.awayKey) ?? "" }
        set { save(newValue, key: Self.awayKey) }
    }

    private func save(_ value: String, key: String) {
        if value.isEmpty { defaults.removeObject(forKey: key) } else { defaults.set(value, forKey: key) }
    }

    // The addresses that are set and valid.
    var usableHome: String? { GufyAddress.normalizeHome(home) }
    var usableAway: String? { GufyAddress.normalizeAway(away) }
}

// Chooses which address to use. With one address set it uses that. With both set it asks Home
// (GET /health, 2 seconds) and falls back to Away. The choice is kept until the network
// changes (`invalidate`), so there is no checking on a timer.
actor GufyAddressPicker {
    struct Choice: Equatable {
        let base: String       // e.g. "http://192.168.1.10:6612"
        let isHome: Bool
        var name: String { isHome ? "Home" : "Away" }
    }

    private let store: GufyAddressStore
    private let http: URLSession
    private let log: @Sendable (String) -> Void
    private var cached: Choice?
    private var checking: Task<Choice, Never>?
    // What was used last, for showing on the page.
    private(set) var lastUsed: Choice?

    init(store: GufyAddressStore, session: URLSession = .shared,
         log: @escaping @Sendable (String) -> Void = { Log.shared.write($0) }) {
        self.store = store
        self.http = session
        self.log = log
    }

    // True when both addresses are set, so a second choice exists.
    var hasBoth: Bool { store.usableHome != nil && store.usableAway != nil }

    // Forget the choice: the network changed, or the address was edited, or a request failed.
    func invalidate() {
        cached = nil
    }

    func choose() async -> Choice? {
        let home = store.usableHome
        let away = store.usableAway
        switch (home, away) {
        case (nil, nil):
            return nil
        case (let only?, nil):
            return remember(Choice(base: only, isHome: true))
        case (nil, let only?):
            return remember(Choice(base: only, isHome: false))
        case (let h?, let a?):
            if let cached = cached, cached.base == h || cached.base == a { return cached }
            if let running = checking { return await running.value }
            let session = http
            let task = Task<Choice, Never> {
                let homeIsUp = await GufyAddressPicker.homeAnswers(h, session)
                return homeIsUp ? Choice(base: h, isHome: true) : Choice(base: a, isHome: false)
            }
            checking = task
            let result = await task.value
            checking = nil
            log("gufy address pick=\(result.isHome ? "home" : "away")")
            return remember(result)
        }
    }

    private func remember(_ choice: Choice) -> Choice {
        cached = choice
        lastUsed = choice
        return choice
    }

    private static func homeAnswers(_ base: String, _ http: URLSession) async -> Bool {
        guard let url = URL(string: base + "/health") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (_, response) = try? await http.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        return status == 200
    }
}
