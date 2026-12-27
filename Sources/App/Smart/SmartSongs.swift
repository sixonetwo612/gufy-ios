import Foundation

// Works out a smart playlist's songs away from the main thread.
@MainActor
enum SmartSongs {
    static func find(_ playlist: SmartPlaylist, tracks: [Track], listening: ListeningModel,
                     downloads: DownloadsModel) async -> [Track] {
        let usage = await listening.usageSnapshot()
        let counts = listening.plexCounts
        let likes = listening.likes
        let traits = TraitsStore.shared.snapshot
        let store = downloads.store
        return await Task.detached(priority: .userInitiated) { () -> [Track] in
            var facts = SmartFacts()
            facts.likes = likes
            for (key, use) in usage {
                facts.plays[key] = use.total
                if use.lastPlayed > 0 { facts.lastPlayed[key] = Date(timeIntervalSince1970: Double(use.lastPlayed)) }
            }
            // Sound facts and downloads are only gathered when a rule or the order asks for them.
            let needsTraits = playlist.order == .tempo || playlist.rules.contains { rule in
                switch rule {
                case .mood, .number(.tempo, _): return true
                default: return false
                }
            }
            if needsTraits || !counts.isEmpty {
                for track in tracks {
                    if needsTraits, let found = traits.traits(for: track) { facts.traits[track.key] = found }
                    if let more = counts[track.key] {
                        facts.plays[track.key] = max(facts.plays[track.key] ?? 0, (track.viewCount ?? 0) + more)
                    }
                }
            }
            if playlist.rules.contains(where: { if case .downloaded = $0 { return true } else { return false } }) {
                facts.downloaded = Set(store.songs.keys)
            }
            return playlist.songs(in: tracks, facts: facts, now: Date(), calendar: .current)
        }.value
    }
}

// What the songs were worked out from: when any of it changes, they are worked out again.
struct SmartStamp: Equatable {
    var playlist: SmartPlaylist?
    var songs: UUID
    var plays: Int
    var history: Int
    var likes: [String: Bool]
    var downloads: Int
    var traits: Int
    var day: Date

    @MainActor
    init(_ playlist: SmartPlaylist?, index: LibraryIndex, listening: ListeningModel, downloads: DownloadsModel) {
        self.playlist = playlist
        songs = index.songsID
        plays = index.playsStamp
        history = listening.historyVersion
        likes = listening.likes
        let asksDownloads = playlist?.rules.contains { if case .downloaded = $0 { return true } else { return false } }
        self.downloads = asksDownloads == true ? downloads.revision : 0
        traits = TraitsStore.shared.known
        day = Calendar.current.startOfDay(for: Date())
    }
}
