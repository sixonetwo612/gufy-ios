import Foundation

// Karaoke: takes the singer's voice out of the song (or plays only the voice), using the voice
// the Gufy server separated from the song (VoiceFile). The phone only subtracts; it never
// separates anything itself.
//
// Modes: Normal (the song as it is), Karaoke (voice taken out, `voiceLevel` of it kept), Voice only.
// The mode lasts while the app runs; it is not saved. Only for songs played from their Original
// file. The voice (about 20 MB) is downloaded on Wi-Fi only (AutoMix's rule) and kept in Caches.
// The demo (-FakePlex) shows Karaoke as on but leaves the sound alone.
@MainActor
final class KaraokeModel: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case normal, karaoke, voiceOnly
        var id: String { rawValue }
        var title: String {
            switch self {
            case .normal: return "Normal"
            case .karaoke: return "Karaoke"
            case .voiceOnly: return "Voice only"
            }
        }
    }

    @Published var mode: Mode = .normal
    // Karaoke mode: how much of the voice stays, 0 (none) ... 1 (all of it).
    @Published var voiceLevel: Double = 0
    // One short line under the controls ("Getting the voice…", "On", "Needs Wi-Fi"); nil = nothing to say.
    @Published private(set) var status: String?

    // Set by GufyApp: true while signed in to the Gufy server.
    var isSignedIn: () -> Bool = { true }
    // Set by GufyApp.
    weak var player: PlayerModel?

    let isFake: Bool
    private let client: GufyServerClient
    private let hashes: HashBook
    private let app: AppModel

    init(client: GufyServerClient, hashes: HashBook, app: AppModel,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex")) {
        self.client = client
        self.hashes = hashes
        self.app = app
        self.isFake = isFake
    }

    // The 403 rule, as AutoMix: the account may not analyse songs until the next sign-in.
    func accountSignedIn() {
        // TODO(builder-C)
    }
}
