import Foundation

// AutoMix: the settings, and the link to the blend maker. PlayerModel does the playing.
//
// Settings (Settings > Sound): AutoMix (on), Keep albums gapless (off), Style (Smooth), Longer blends (off), Use on mobile data (off).
// Blends are made only on Wi-Fi unless mobile data is allowed (a blend is 7 to 20 MB of audio) and only when signed in to the
// Gufy server. A 403 from the server means this account may not analyse songs: AutoMix then
// waits until the next sign-in. The demo (-FakePlex) has AutoMix off unless -FakeAutoMix is given.
@MainActor
final class AutoMixModel: ObservableObject {
    @Published var enabled: Bool { didSet { if enabled != oldValue { save(enabled, Self.enabledKey) } } }
    @Published var gapless: Bool { didSet { if gapless != oldValue { save(gapless, Self.gaplessKey) } } }
    @Published var longBlends: Bool { didSet { if longBlends != oldValue { save(longBlends, Self.longKey) } } }
    @Published var style: AutoMixStyle { didSet { if style != oldValue { defaultsSave(style.rawValue, Self.styleKey) } } }
    // "Next mix style" (Now Playing > More): a style for the next blend only. nil = Default (the Settings style).
    // The player puts it back to nil once that blend has played or a song change dropped it.
    @Published var nextMixStyle: AutoMixStyle? = nil
    @Published var mobileData: Bool { didSet { if mobileData != oldValue { save(mobileData, Self.mobileDataKey) } } }

    static let enabledKey = "automix.enabled"
    static let gaplessKey = "automix.gapless"
    static let longKey = "automix.long"
    static let styleKey = "automix.style"
    static let mobileDataKey = "automix.mobileData"

    let isFake: Bool
    // Set by GufyApp: true while signed in to the Gufy server.
    var isSignedIn: () -> Bool = { true }

    private let maker: BlendMaker
    private let defaults: UserDefaults
    private let persists: Bool
    private var notAllowed = false

    init(maker: BlendMaker,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex"),
         defaults: UserDefaults = .standard) {
        self.maker = maker
        self.isFake = isFake
        self.defaults = defaults
        // The demo saves nothing, so UI tests never leave settings behind for each other.
        self.persists = !isFake
        if isFake {
            enabled = ProcessInfo.processInfo.arguments.contains("-FakeAutoMix")
            gapless = false
            longBlends = false
            style = .smooth
            mobileData = false
        } else {
            enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
            gapless = defaults.object(forKey: Self.gaplessKey) as? Bool ?? false
            longBlends = defaults.object(forKey: Self.longKey) as? Bool ?? false
            style = (defaults.string(forKey: Self.styleKey)).flatMap(AutoMixStyle.init(rawValue:)) ?? .smooth
            mobileData = defaults.object(forKey: Self.mobileDataKey) as? Bool ?? false
        }
    }

    // After a settings restore: read the five AutoMix switches again (the demo keeps its own).
    func reloadFromDefaults() {
        guard !isFake else { return }
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        gapless = defaults.object(forKey: Self.gaplessKey) as? Bool ?? false
        longBlends = defaults.object(forKey: Self.longKey) as? Bool ?? false
        style = (defaults.string(forKey: Self.styleKey)).flatMap(AutoMixStyle.init(rawValue:)) ?? .smooth
        mobileData = defaults.object(forKey: Self.mobileDataKey) as? Bool ?? false
    }

    // A blend is asked for once the song has this many seconds left. The demo asks at once.
    var testWindow: Double?      // tests: a normal window (the demo's is endless)
    var window: Double {
        if let test = testWindow { return test }
        return isFake ? 1_000_000 : AutoMixRules.windowSeconds
    }

    // Why no blend can be made right now (nil when it can). Used for the log.
    func blockReason(network: NetworkState) -> String? {
        if isFake { return nil }
        if !isSignedIn() { return "signed out" }
        if notAllowed { return "not allowed" }
        if !network.isOnline { return "offline" }
        // Low Data Mode always blocks. Off Wi-Fi (or a hotspot) only blocks when mobile data is not allowed.
        if network.isConstrained { return mobileData ? "low data mode" : "not on wifi" }
        if !mobileData && (!network.onWiFi || network.isExpensive) { return "not on wifi" }
        return nil
    }

    // Asks the server to start analysing songs early. Does nothing when AutoMix is off, the demo
    // is running, or a blend could not be made right now anyway.
    func warm(_ songs: [BlendSong], network: NetworkState) {
        guard enabled, !isFake, !songs.isEmpty, blockReason(network: network) == nil else { return }
        let maker = self.maker
        Task.detached(priority: .utility) { await maker.warm(songs) }
    }

    // Called after a successful sign-in: a new account may be allowed.
    func accountSignedIn() {
        notAllowed = false
    }

    // Makes one blend. A 403 is remembered (until the next sign-in) and thrown again.
    // `earliest` (optional) is the earliest second the blend may start ("Mix into this now"); `oneOff` is the Next mix style.
    func make(out: BlendSong, in incoming: BlendSong, position: Double, earliest: Double? = nil,
              oneOff: AutoMixStyle? = nil) async throws -> MadeBlend {
        do {
            return try await maker.make(out: out, in: incoming, position: position, earliest: earliest,
                                        options: options(oneOff: oneOff))
        } catch GufyError.notAllowed {
            notAllowed = true
            throw GufyError.notAllowed
        }
    }

    // The blend options for the style chosen now ("Longer blends" counts for Smooth and Natural).
    var options: AutoMixOptions { style.options(longerBlends: longBlends) }

    // The options for one blend: the one-off style when there is one, else the Settings style.
    func options(oneOff: AutoMixStyle?) -> AutoMixOptions {
        return (oneOff ?? style).options(longerBlends: longBlends)
    }

    private func defaultsSave(_ value: String, _ key: String) {
        guard persists else { return }
        defaults.set(value, forKey: key)
    }

    private func save(_ value: Bool, _ key: String) {
        guard persists else { return }
        defaults.set(value, forKey: key)
    }
}
