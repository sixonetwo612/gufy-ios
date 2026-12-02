import Foundation

// The Song info sheet's data: what the Gufy server worked out about the song playing
// (tempo, key, sections, where the singing is, energy per bar). See SongMap.
//
// Only for songs played from their Original file (the server knows a song by its file's hash).
// The map is small, so it is fetched on any network. Nothing runs until the sheet asks.
// The demo (-FakePlex) shows a fixed made-up map (FakeSongMap) and never calls the server.
@MainActor
final class SongInfoModel: ObservableObject {
    enum Status: Equatable {
        case idle                 // nothing asked yet
        case loading
        case ready(SongMap)
        case waiting              // the server is still working the song out (asked it to)
        case unavailable(String)  // a short reason to show, e.g. "Play the Original file to see song info."
    }

    @Published private(set) var status: Status = .idle

    // Set by GufyApp: true while signed in to the Gufy server.
    var isSignedIn: () -> Bool = { true }

    let isFake: Bool
    private let client: GufyServerClient
    private let hashes: HashBook

    init(client: GufyServerClient, hashes: HashBook,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex")) {
        self.client = client
        self.hashes = hashes
        self.isFake = isFake
    }

    // Loads the map for `song` (PlayerModel.currentSong). Called when the sheet opens and when
    // the song changes while it is open. A newer call replaces an older one's answer.
    func load(_ song: BlendSong?) async {
        // TODO(builder-B)
        status = .unavailable("Song info is coming soon.")
    }
}
