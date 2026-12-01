import Foundation

// A small random number generator that gives the same numbers for the same seed
// (SplitMix64). Used so the smart shuffle can be tested with fixed answers.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// What the shuffle needs to know about one song.
struct ShuffleEntry: Equatable {
    let key: String
    let artist: String
    let album: String
}

// What the shuffle knows about the listener.
struct SmartShuffleContext {
    var lastPlayed: [String: Int] = [:]   // song key -> seconds since 1970 of its last play
    var liked: Set<String> = []
    var now: Int
    var seed: UInt64
}

// Smart shuffle: a random order that
// - never puts the same artist twice in a row and keeps the same album at least
//   `albumGap` songs apart, wherever the songs allow it;
// - puts songs played in the last two days after all the others;
// - gently favours liked songs (they are 1.6 times as likely to come early).
// A pure function: the same songs, context and seed always give the same order.
enum SmartShuffle {
    static let recentSeconds = 2 * 86_400
    static let albumGap = 3
    static let likedWeight = 1.6
    static let window = 40            // how far down the list a song is looked for
    static let tightLimit = 200       // below this many songs left, a crowded artist is placed first

    // The new order as positions in `entries`. When `first` is given, that song stays first.
    static func order(_ entries: [ShuffleEntry], first: Int? = nil, context: SmartShuffleContext) -> [Int] {
        var generator = SeededGenerator(seed: context.seed)
        let cutoff = context.now - recentSeconds

        // 1. A weighted random order: a higher weight tends to land earlier.
        var fresh: [(index: Int, rank: Double)] = []
        var recent: [(index: Int, rank: Double)] = []
        for (index, entry) in entries.enumerated() where index != first {
            let draw = max(Double.random(in: 0..<1, using: &generator), 1e-12)
            let weight = context.liked.contains(entry.key) ? likedWeight : 1.0
            let rank = pow(draw, 1.0 / weight)
            if let last = context.lastPlayed[entry.key], last >= cutoff {
                recent.append((index, rank))
            } else {
                fresh.append((index, rank))
            }
        }
        let byRank: ((index: Int, rank: Double), (index: Int, rank: Double)) -> Bool = { a, b in
            a.rank != b.rank ? a.rank > b.rank : a.index < b.index
        }
        fresh.sort(by: byRank)
        recent.sort(by: byRank)
        let pool = (fresh + recent).map { $0.index }
        let boundary = fresh.count

        // 2. Walk the list and pick songs that keep artists and albums apart.
        var result: [Int] = []
        result.reserveCapacity(entries.count)
        var lastArtist = ""
        var lastAlbums: [String] = []
        var used = [Bool](repeating: false, count: pool.count)
        var head = 0
        var remaining = pool.count
        var artistLeft: [String: Int] = [:]
        for index in pool { artistLeft[entries[index].artist, default: 0] += 1 }

        func place(_ index: Int) {
            result.append(index)
            lastArtist = entries[index].artist
            if !entries[index].album.isEmpty {
                lastAlbums.append(entries[index].album)
                if lastAlbums.count > albumGap { lastAlbums.removeFirst() }
            }
        }
        if let first = first, entries.indices.contains(first) { place(first) }

        func artistOK(_ index: Int) -> Bool {
            let artist = entries[index].artist
            return artist.isEmpty || artist != lastArtist
        }
        func albumOK(_ index: Int) -> Bool {
            let album = entries[index].album
            return album.isEmpty || !lastAlbums.contains(album)
        }

        while remaining > 0 {
            while head < pool.count && used[head] { head += 1 }
            // Songs played lately stay behind the others until the others run out.
            let limit = head < boundary ? boundary : pool.count
            var picked: Int?

            // A crowded artist near the end has to be spread out now, or its songs end up side by side.
            if remaining <= tightLimit,
               let crowded = artistLeft.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
               !crowded.key.isEmpty, crowded.value * 2 >= remaining + 1, crowded.key != lastArtist {
                var position = head
                var fallback: Int?
                while position < pool.count {
                    if !used[position], entries[pool[position]].artist == crowded.key {
                        if albumOK(pool[position]) { picked = position; break }
                        if fallback == nil { fallback = position }
                    }
                    position += 1
                }
                if picked == nil { picked = fallback }
            }

            // Both rules, then only the artist rule, then anything.
            if picked == nil {
                for level in 0..<2 {
                    var seen = 0
                    var position = head
                    while position < limit && seen < window {
                        if !used[position] {
                            seen += 1
                            let index = pool[position]
                            if artistOK(index) && (level == 1 || albumOK(index)) {
                                picked = position
                                break
                            }
                        }
                        position += 1
                    }
                    if picked != nil { break }
                }
            }
            let position = picked ?? head
            used[position] = true
            remaining -= 1
            let index = pool[position]
            artistLeft[entries[index].artist, default: 1] -= 1
            place(index)
        }
        return result
    }
}
