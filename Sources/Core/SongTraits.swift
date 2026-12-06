import Foundation

// Batch 5 contract: one song's sound, as the Gufy server's analyzer measured it for every library song.
// It comes from POST /api/analysis/features (up to 500 Plex file paths per call), whose answer is
//   {"songs":[{"file": "<Plex path>", "sound": {"hash": "...", "bpm": 123.4, "features":
//       {"level":0.21,"low":0.5,"mid":0.3,"high":0.2,"zcr":0.06,"key":9,"lufs":-9.5,"peak":0.98}}}]}
// ("bpm", "features", "key" and "lufs" may each be missing or null). The features come from the desktop
// engine's similar.rs: level = RMS loudness 0..1 over 40 s, low/mid/high = share of the sound in each band,
// zcr = zero-crossing rate, key = tonic (0 = C) plus 12 for minor keys, lufs = perceived loudness.
//
// Rules that must always hold (pinned by SongTraitsTests):
// - A song with no "features", or level <= 0.0001 (the analyzer's "unreadable" marker), has no traits (nil).
// - key is nil or 0...23; anything else read from the server becomes nil.
// - energy is always 0...1.
// - Everything here is pure and cheap: no I/O, safe off the main thread.
struct SongTraits: Codable, Equatable, Hashable, Sendable {
    var bpm: Double?      // nil when the server has no tempo
    var key: Int?         // 0-11 major tonic (0 = C, 9 = A), 12-23 minor tonic + 12; nil when unknown
    var level: Double
    var low: Double
    var mid: Double
    var high: Double
    var zcr: Double
    var lufs: Double?

    // The server's "sound" object, as sent.
    struct Wire: Decodable {
        struct Features: Decodable {
            let level: Double
            let low: Double
            let mid: Double
            let high: Double
            let zcr: Double
            let key: Int?
            let lufs: Double?
        }
        let bpm: Double?
        let features: Features?
    }

    // nil for an unreadable or unanalysed song (see the rules above).
    init?(wire: Wire) {
        guard let f = wire.features, f.level > 0.0001 else { return nil }
        self.init(bpm: wire.bpm.flatMap { $0 > 0 ? $0 : nil }, key: f.key.flatMap { (0...23).contains($0) ? $0 : nil },
                  level: f.level, low: f.low, mid: f.mid, high: f.high, zcr: f.zcr, lufs: f.lufs)
    }

    init(bpm: Double?, key: Int?, level: Double, low: Double, mid: Double, high: Double, zcr: Double, lufs: Double?) {
        self.bpm = bpm
        self.key = key
        self.level = level
        self.low = low
        self.mid = mid
        self.high = high
        self.zcr = zcr
        self.lufs = lufs
    }

    var isMinor: Bool { (key ?? 0) >= 12 }

    // How loud and driving the song feels, 0...1: perceived loudness mapped from -30 LUFS (0) to -6 LUFS (1).
    // Without lufs the RMS level in dB stands in for it. Examples: lufs -30 -> 0, -18 -> 0.5, -6 -> 1, -3 -> 1;
    // no lufs and level 0.1 (-20 dB) -> 0.4167.
    var energy: Double {
        let db = lufs ?? 20 * log10(max(level, 0.0001))
        return min(1, max(0, (db + 30) / 24))
    }

    // The share of the sound in the high band, 0...1 (0.33 when the bands are all 0).
    var brightness: Double {
        let total = low + mid + high
        return total > 0 ? high / total : 1.0 / 3
    }

    // Camelot wheel name, e.g. C major "8B", A minor "8A", G major "9B", E minor "9A", B major "1B", F major "7B".
    var camelot: String? {
        guard let key else { return nil }
        return SongTraits.camelot(key: key)
    }

    static func camelot(key: Int) -> String {
        let tonic = key % 12
        let major = key >= 12 ? (tonic + 3) % 12 : tonic   // a minor key shares the number of its relative major
        let number = ((major * 7) % 12 + 7) % 12 + 1
        return "\(number)\(key >= 12 ? "A" : "B")"
    }

    // Musical name, e.g. 0 -> "C", 9 -> "A", 21 -> "Am", 15 -> "E♭m".
    static func keyName(key: Int) -> String {
        let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        return names[key % 12] + (key >= 12 ? "m" : "")
    }

    // Made-up but stable traits for -FakePlex (UI tests, demo): the same id always gives the same traits.
    // bpm 80...159, key 0...23, energy spread over the range. Uses FNV-1a of the id, never hashValue (it changes per launch).
    static func fake(id: String) -> SongTraits {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in id.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100000001b3
        }
        let bpm = 80 + Double(h % 80)
        let key = Int((h >> 8) % 24)
        let lufs = -24 + Double((h >> 16) % 18)          // -24 ... -7
        let low = 0.2 + Double((h >> 24) % 50) / 100       // 0.2 ... 0.69
        let high = 0.05 + Double((h >> 32) % 30) / 100     // 0.05 ... 0.34
        let mid = max(0.05, 1 - low - high)
        let zcr = 0.02 + Double((h >> 40) % 10) / 100
        return SongTraits(bpm: bpm, key: key, level: pow(10, lufs / 20), low: low, mid: mid, high: high, zcr: zcr, lufs: lufs)
    }
}

// How well two keys mix, as the desktop engine's key_distance: the same key 0, relative major/minor 0.2,
// a fifth away in the same mode 0.4, anything else 1. Unknown on either side 0.5.
// In Camelot terms: same name 0, same number other letter 0.2, one number away same letter 0.4.
enum KeyMatch {
    static func distance(_ a: Int?, _ b: Int?) -> Double {
        guard let a, let b else { return 0.5 }
        let (ta, ma) = (a % 12, a >= 12)
        let (tb, mb) = (b % 12, b >= 12)
        if a == b { return 0 }
        if ma != mb && ((!ma && tb == (ta + 9) % 12) || (!mb && ta == (tb + 9) % 12)) { return 0.2 }
        if ma == mb && (tb == (ta + 7) % 12 || tb == (ta + 5) % 12) { return 0.4 }
        return 1
    }
}

// How far apart two tempos are, as a fraction, counting half and double time as the same tempo:
// 120 vs 126 -> 0.05; 120 vs 60 -> 0; 120 vs 246 -> 0.025; unknown on either side -> 0.08.
enum TempoMatch {
    static func gap(_ a: Double?, _ b: Double?) -> Double {
        guard let a, let b, a > 0, b > 0 else { return 0.08 }
        let d = min(abs(log(a / b)), abs(log(a / (2 * b))), abs(log(2 * a / b)))
        return exp(d) - 1
    }
}

// A rough mood for search (Search > Mood). One mood per song, first rule that fits wins
// (energy e, bpm b with 110 standing in for unknown, minor m):
//   1. e >= 0.7 and b >= 120  -> m ? intense : energetic
//   2. e < 0.4                -> m ? melancholy : calm
//   3. m                      -> dark
//   4. b >= 110               -> happy
//   5. otherwise              -> chill
enum Mood: String, CaseIterable, Codable, Identifiable, Sendable {
    case energetic, intense, happy, chill, calm, melancholy, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .energetic: return "Energetic"
        case .intense: return "Intense"
        case .happy: return "Happy"
        case .chill: return "Chill"
        case .calm: return "Calm"
        case .melancholy: return "Melancholy"
        case .dark: return "Dark"
        }
    }

    static func of(_ t: SongTraits) -> Mood {
        let e = t.energy
        let b = t.bpm ?? 110
        let m = t.isMinor
        if e >= 0.7 && b >= 120 { return m ? .intense : .energetic }
        if e < 0.4 { return m ? .melancholy : .calm }
        if m { return .dark }
        if b >= 110 { return .happy }
        return .chill
    }
}

// Tempo bands for search (Search > Tempo), by the measured bpm (no half/double folding):
// slow < 90, medium 90..<120, fast 120..<140, veryFast >= 140. An unknown tempo is in no band.
enum TempoBand: String, CaseIterable, Identifiable, Sendable {
    case slow, medium, fast, veryFast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slow: return "Slow"
        case .medium: return "Medium"
        case .fast: return "Fast"
        case .veryFast: return "Very fast"
        }
    }

    func contains(_ bpm: Double?) -> Bool {
        guard let bpm else { return false }
        switch self {
        case .slow: return bpm < 90
        case .medium: return bpm >= 90 && bpm < 120
        case .fast: return bpm >= 120 && bpm < 140
        case .veryFast: return bpm >= 140
        }
    }
}
