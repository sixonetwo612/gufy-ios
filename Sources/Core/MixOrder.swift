import Foundation

// Batch 5 contract: putting songs in an order that blends well ("Smooth order" on the Queue page) and
// picking a set from the library ("Build a set"). Pure and deterministic; safe off the main thread.
// Pinned by MixOrderTests.

// A library song as Build a set and More like this see it.
struct SetCandidate: Equatable, Sendable {
    let id: String          // Track.key
    let artist: String      // the song's own artist (trackArtist when set, else artist)
    let genre: String       // "" when unknown
    let seconds: Double     // length; 0 or less counts as 210 s
    let traits: SongTraits
}

// The energy path of a built set. `e0` is the first song's energy, `f` how far into the set (0...1) the next song starts.
enum SetShape: String, CaseIterable, Identifiable, Sendable {
    case steady, rise, peak

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steady: return "Steady"
        case .rise: return "Build up"
        case .peak: return "Up and down"
        }
    }

    // steady: e0; rise: e0 + 0.3 f; peak: e0 + 0.3 sin(pi f); all capped at 1.
    func target(e0: Double, f: Double) -> Double {
        switch self {
        case .steady: return min(1, e0)
        case .rise: return min(1, e0 + 0.3 * f)
        case .peak: return min(1, e0 + 0.3 * sin(Double.pi * f))
        }
    }
}

enum MixOrder {
    // How rough the change from `a` to `b` is; smaller is smoother, and it is symmetric:
    //   KeyMatch.distance + 4 * min(TempoMatch.gap, 0.25) + 0.5 * |energy a - energy b|
    // Either side unknown (nil) -> 1.5. Examples (equal energy): same key and tempo 0; 120 vs 126 bpm same key 0.2;
    // C major vs G major at 120 bpm 0.4; C major vs F♯ major at 120 vs 140 bpm 1.6667.
    static func cost(_ a: SongTraits?, _ b: SongTraits?) -> Double {
        guard let a, let b else { return 1.5 }
        return KeyMatch.distance(a.key, b.key) + 4 * min(TempoMatch.gap(a.bpm, b.bpm), 0.25) + 0.5 * abs(a.energy - b.energy)
    }

    // Only this many upcoming songs are reordered; songs after them keep their places at the end.
    static let mostReordered = 300

    // Total cost of playing `order` (indices into `songs`) right after `anchor` (the playing song; nil = none,
    // then the first song in `order` has no cost in front of it).
    static func pathCost(anchor: SongTraits?, songs: [SongTraits?], order: [Int]) -> Double {
        var total = 0.0
        var previous: SongTraits? = anchor
        var first = anchor == nil
        for index in order {
            if !first { total += cost(previous, songs[index]) }
            first = false
            previous = songs[index]
        }
        return total
    }

    // Smooth order for the upcoming queue: a permutation of 0..<songs.count (indices into `songs`).
    //
    // Rules that must always hold:
    // - The answer is always a permutation of 0..<songs.count; the same input always gives the same answer.
    // - Only the first `mostReordered` songs move; the rest follow in their own order.
    // - Within those, songs with traits come first; songs without traits follow in their own order.
    // - The known songs' pathCost after `anchor` is never higher than in the original order. If the new order
    //   is not cheaper by more than 1e-9, the answer is the identity (the queue does not change at all).
    //
    // Algorithm: greedy nearest neighbour from the anchor (no anchor: the first known song starts), ties to the lower
    // index; then 2-opt on the open path (the start is fixed after the anchor, the end is free): for i in 0..<m,
    // j in i+1..<m, reversing path[i...j] when that lowers the cost by more than 1e-9; at most 8 passes, stopping
    // early when a pass changes nothing.
    static func smoothOrder(anchor: SongTraits?, songs: [SongTraits?]) -> [Int] {
        let n = songs.count
        let identity = Array(0..<n)
        let head = min(n, mostReordered)
        let known = (0..<head).filter { songs[$0] != nil }
        let unknown = (0..<head).filter { songs[$0] == nil }
        guard known.count >= 2 else { return identity }

        // Greedy.
        var path: [Int] = []
        var left = known
        var current: SongTraits? = anchor
        if anchor == nil {
            path.append(left.removeFirst())
            current = songs[path[0]]
        }
        while !left.isEmpty {
            var best = 0
            var bestCost = Double.infinity
            for (slot, index) in left.enumerated() {
                let c = cost(current, songs[index])
                if c < bestCost - 1e-12 {
                    bestCost = c
                    best = slot
                }
            }
            let chosen = left.remove(at: best)
            path.append(chosen)
            current = songs[chosen]
        }

        // 2-opt. With no anchor the first song stays first.
        let first = anchor == nil ? 1 : 0
        func edge(_ a: Int?, _ b: Int?) -> Double {
            // a == nil is the anchor; b == nil is "past the end".
            guard let b else { return 0 }
            guard let a else { return anchor == nil ? 0 : cost(anchor, songs[b]) }
            return cost(songs[a], songs[b])
        }
        let m = path.count
        var pass = 0
        var changed = true
        while changed && pass < 8 {
            changed = false
            pass += 1
            for i in first..<m {
                for j in (i + 1)..<m {
                    let before: Int? = i == 0 ? nil : path[i - 1]
                    let after: Int? = j + 1 < m ? path[j + 1] : nil
                    let old = edge(before, path[i]) + edge(path[j], after)
                    let new = edge(before, path[j]) + edge(path[i], after)
                    if new < old - 1e-9 {
                        path[i...j].reverse()
                        changed = true
                    }
                }
            }
        }

        let originalCost = pathCost(anchor: anchor, songs: songs, order: known)
        let newCost = pathCost(anchor: anchor, songs: songs, order: path)
        guard newCost < originalCost - 1e-9 else { return identity }
        return path + unknown + Array(head..<n)
    }

    // Build a set: the ids of the songs to play, starting with `seed`, about `minutes` long.
    //
    // Rules that must always hold:
    // - The first id is seed.id; no id appears twice; every id is seed.id or from `pool` (a pool entry with the
    //   seed's id is never picked).
    // - Songs are added while the total length is under minutes * 60; the song that reaches it is the last one.
    //   The set is shorter only when the pool runs out.
    // - The same artist (compared case-insensitively) never plays within 3 songs of itself, unless every
    //   remaining song breaks that rule; then the rule is dropped for that one pick.
    //
    // Algorithm: total = seed length, current = seed. While total < minutes * 60: f = total / (minutes * 60),
    // target = shape.target(e0: seed energy, f: f); pick the unused pool song with the lowest
    //   cost(current, song) + 1.5 * |song energy - target|
    // (ties: the earlier one in `pool`), skipping artists of the last 3 picked songs (seed included) as above.
    static func buildSet(seed: SetCandidate, pool: [SetCandidate], minutes: Double, shape: SetShape) -> [String] {
        func length(_ c: SetCandidate) -> Double { c.seconds > 0 ? c.seconds : 210 }
        let goal = minutes * 60
        var ids = [seed.id]
        var used: Set<String> = [seed.id]
        var recent = [seed.artist.lowercased()]
        var total = length(seed)
        var current = seed.traits
        let e0 = seed.traits.energy

        while total < goal {
            let target = shape.target(e0: e0, f: total / goal)
            var pick: Int?
            var pickRuleBreaker: Int?
            var bestScore = Double.infinity
            var bestBreakerScore = Double.infinity
            for (index, c) in pool.enumerated() where !used.contains(c.id) {
                let score = cost(current, c.traits) + 1.5 * abs(c.traits.energy - target)
                if recent.contains(c.artist.lowercased()) {
                    if score < bestBreakerScore - 1e-12 {
                        bestBreakerScore = score
                        pickRuleBreaker = index
                    }
                } else if score < bestScore - 1e-12 {
                    bestScore = score
                    pick = index
                }
            }
            guard let chosen = pick ?? pickRuleBreaker else { break }
            let c = pool[chosen]
            ids.append(c.id)
            used.insert(c.id)
            recent.append(c.artist.lowercased())
            if recent.count > 3 { recent.removeFirst() }
            total += length(c)
            current = c.traits
        }
        return ids
    }
}
