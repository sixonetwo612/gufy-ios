import Foundation

// What Autoplay and the smart Shuffle button see: songs with their traits when the server has them (nil when not).
struct NextSongPoolData: Sendable {
    let pool: [NextSongCandidate]
    let spread: TraitSpread
}

// The library as candidates. Built once off the main thread and kept until the library or the known traits change.
@MainActor
final class NextSongPool {
    static let shared = NextSongPool()

    private var stamp = ""
    private var kept: NextSongPoolData?

    func candidates(for tracks: [Track], store: TraitsStore) async -> (pool: [NextSongCandidate], spread: TraitSpread) {
        let key = "\(tracks.count)|\(tracks.first?.key ?? "")|\(tracks.last?.key ?? "")|\(store.known)|\(store.fake)"
        if key == stamp, let kept = kept { return (kept.pool, kept.spread) }
        let snapshot = store.snapshot
        let built = await Task.detached(priority: .userInitiated) { NextSongPool.build(tracks, snapshot) }.value
        stamp = key
        kept = built
        return (built.pool, built.spread)
    }

    nonisolated static func build(_ tracks: [Track], _ snapshot: TraitsSnapshot) -> NextSongPoolData {
        var pool: [NextSongCandidate] = []
        var known: [SongTraits] = []
        pool.reserveCapacity(tracks.count)
        for track in tracks {
            let traits = snapshot.traits(for: track)
            if let traits = traits { known.append(traits) }
            pool.append(NextSongCandidate(track: track, traits: traits))
        }
        return NextSongPoolData(pool: pool, spread: TraitSpread.of(known))
    }
}
