import Foundation

// Batch 5 contract: every library song's traits (SongTraits), by its Plex file path (Track.part).
// Builder "traits" fills in loading, saving and refreshing; other code only uses `traits(for:)`, `known`
// and `objectWillChange`.
//
// Rules that must always hold:
// - With -FakePlex, traits(for:) is SongTraits.fake(id: track.key) for every song, and nothing touches the network.
// - Battery (DESIGN.md "Performance and battery"): traits are fetched in one burst of POST /api/analysis/features
//   calls (500 paths each), only on Wi-Fi without Low Data Mode, only while signed in to the Gufy server with the
//   analyse right, and only for songs not asked about in the last 7 days. They are kept on disk (Caches) and read
//   back at launch off the main thread. No timers or polling.
// - traits(for:) is a dictionary lookup: cheap enough to call from a list row.
@MainActor
final class TraitsStore: ObservableObject {
    static let shared = TraitsStore(fake: ProcessInfo.processInfo.arguments.contains("-FakePlex"))

    let fake: Bool
    @Published private(set) var byFile: [String: SongTraits] = [:]

    init(fake: Bool) {
        self.fake = fake
    }

    func traits(for track: Track) -> SongTraits? {
        if fake { return SongTraits.fake(id: track.key) }
        return byFile[track.part]
    }

    // How many library songs have traits (shown on Build a set / search when few are known yet).
    var known: Int { byFile.count }

    // TODO(builder traits): read the disk cache, then fetch what is missing for `tracks` (rules above).
    func refresh(tracks: [Track]) async {}
}
