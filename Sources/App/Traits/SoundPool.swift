import Foundation

// Everything Build a set and More like this need about the whole library, worked out once off the main thread:
// the songs that have traits (as SetCandidate), how widely their sound is spread, and each song by key.
struct SoundPoolData: Sendable {
    let candidates: [SetCandidate]
    let spread: TraitSpread
    let tracks: [String: Track]

    static let empty = SoundPoolData(candidates: [], spread: TraitSpread(), tracks: [:])

    // The songs that may be suggested: held-back ones are left out (Core/SuggestLess.swift).
    func allowedCandidates(_ list: SuggestLess, day: Int = SuggestLess.day()) -> [SetCandidate] {
        guard !list.entries.isEmpty else { return candidates }
        let kept = Set(list.allowed(Array(tracks.values), day: day).map { $0.key })
        return candidates.filter { kept.contains($0.id) }
    }

    // Library songs in the order the ids give (ids that are not in the library are skipped).
    func songs(_ ids: [String]) -> [Track] {
        return ids.compactMap { tracks[$0] }
    }
}

@MainActor
final class SoundPool {
    static let shared = SoundPool()

    private var stamp = ""
    private var data: SoundPoolData?

    // The pool for this library and these traits. It is kept until the library or the number of known traits changes.
    func data(for tracks: [Track], store: TraitsStore) async -> SoundPoolData {
        let key = "\(tracks.count)|\(tracks.first?.key ?? "")|\(tracks.last?.key ?? "")|\(store.known)|\(store.fake)"
        if key == stamp, let kept = data { return kept }
        let snapshot = store.snapshot
        let built = await Task.detached(priority: .userInitiated) { SoundPool.build(tracks, snapshot) }.value
        stamp = key
        data = built
        return built
    }

    nonisolated static func build(_ tracks: [Track], _ snapshot: TraitsSnapshot) -> SoundPoolData {
        var candidates: [SetCandidate] = []
        var byKey: [String: Track] = [:]
        for track in tracks {
            byKey[track.key] = track
            guard let traits = snapshot.traits(for: track) else { continue }
            candidates.append(SetCandidate(id: track.key, artist: track.shownArtist, genre: track.genre,
                                           seconds: Double(track.durationMs ?? 0) / 1000, traits: traits))
        }
        return SoundPoolData(candidates: candidates, spread: TraitSpread.of(candidates.map { $0.traits }), tracks: byKey)
    }
}

// "8A · 124 BPM" for a song's sound line (parts that are unknown are left out).
enum SoundLine {
    static func text(_ traits: SongTraits?) -> String {
        guard let traits = traits else { return "" }
        var parts: [String] = []
        if let key = traits.camelot { parts.append(key) }
        if let bpm = traits.bpm { parts.append("\(Int(bpm.rounded())) BPM") }
        return parts.joined(separator: " · ")
    }
}

// What the pages say when the server has not worked the sound out.
enum SoundText {
    static let needsAnalysis = "Needs the Gufy server's song analysis."
}
