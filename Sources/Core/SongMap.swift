import Foundation

// What the Gufy server worked out about a song (`GET /api/analysis/{hash}/map`, the server's
// analyzer/gufy_analyzer/songmap.py). Shown on the Song info sheet. Every field but `version`
// and `duration` may be missing or null (a song with no beat has no tempo; no music, no key).
//
// The JSON: {"version":1, "duration":212.4, "tempo":{"bpm":122.03,"steady":0.91} or null,
//   "key":{"camelot":"8A","strength":0.71,"chroma":[12 numbers]} or null,
//   "intro_end":15.2 or null, "outro_start":190.0 or null, "sections":[0.0, 16.0, 48.0] or null,
//   "singing":[[12.0, 40.5], [60.0, 90.0]] or null,
//   "energy":{"per":"bar","starts":[0.5, 2.46, ...],"values":[0.42, 0.55, ...]} or null}
// `sections` are start times in seconds, `singing` [start, end] stretches, `energy` one number
// 0...1 per bar and `energyStarts` where each bar begins (the server's bar lines = its downbeats).
// Older maps (and the fakes) sent `energy` as a plain list; that still decodes, with no starts.
// Unknown fields are ignored. (Batch 9e: before this fix a real map failed to decode at all.)
struct SongMap: Decodable, Equatable {
    struct Tempo: Decodable, Equatable {
        var bpm: Double
        var steady: Double
    }

    struct Key: Decodable, Equatable {
        var camelot: String
        var strength: Double
    }

    var version: Int
    var duration: Double
    var tempo: Tempo?
    var key: Key?
    var introEnd: Double?
    var outroStart: Double?
    var sections: [Double]?
    var singing: [[Double]]?
    var energy: [Double]?
    var energyStarts: [Double]?   // bar start times in seconds, same count as `energy`; nil for the old list form

    private enum CodingKeys: String, CodingKey {
        case version, duration, tempo, key, sections, singing, energy
        case introEnd = "intro_end"
        case outroStart = "outro_start"
    }

    private struct EnergyObject: Decodable {
        var starts: [Double]?
        var values: [Double]
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        duration = try c.decode(Double.self, forKey: .duration)
        tempo = try c.decodeIfPresent(Tempo.self, forKey: .tempo)
        key = try c.decodeIfPresent(Key.self, forKey: .key)
        introEnd = try c.decodeIfPresent(Double.self, forKey: .introEnd)
        outroStart = try c.decodeIfPresent(Double.self, forKey: .outroStart)
        sections = try c.decodeIfPresent([Double].self, forKey: .sections)
        singing = try c.decodeIfPresent([[Double]].self, forKey: .singing)
        if let list = try? c.decodeIfPresent([Double].self, forKey: .energy) {
            energy = list
            energyStarts = nil
        } else if let object = try? c.decodeIfPresent(EnergyObject.self, forKey: .energy) {
            energy = object.values
            energyStarts = object.starts.flatMap { $0.count == object.values.count ? $0 : nil }
        } else {
            energy = nil
            energyStarts = nil
        }
    }

    init(version: Int = 1, duration: Double, tempo: Tempo? = nil, key: Key? = nil,
         introEnd: Double? = nil, outroStart: Double? = nil, sections: [Double]? = nil,
         singing: [[Double]]? = nil, energy: [Double]? = nil, energyStarts: [Double]? = nil) {
        self.version = version
        self.duration = duration
        self.tempo = tempo
        self.key = key
        self.introEnd = introEnd
        self.outroStart = outroStart
        self.sections = sections
        self.singing = singing
        self.energy = energy
        self.energyStarts = energyStarts
    }
}

extension SongMap {
    // "122 BPM" (rounded to a whole number); nil without a tempo or with bpm <= 0.
    var bpmText: String? {
        guard let tempo = tempo, tempo.bpm.isFinite, tempo.bpm > 0 else { return nil }
        return "\(Int(tempo.bpm.rounded())) BPM"
    }

    // True when the tempo holds steady (steady >= 0.8).
    var isSteady: Bool {
        guard let tempo = tempo else { return false }
        return tempo.steady >= 0.8
    }

    // "A minor · 8A"; just "8A" when the code is not on the wheel; nil without a key.
    var keyText: String? {
        guard let key = key else { return nil }
        let code = key.camelot.trimmingCharacters(in: .whitespaces).uppercased()
        if code.isEmpty { return nil }
        if let name = Camelot.keyName(code) { return "\(name) · \(code)" }
        return code
    }

    // The index of the section playing at `seconds` (the last start <= seconds); nil without
    // sections or before the first start. Example: sections [0, 16, 48]: 0 -> 0, 15.9 -> 0, 16 -> 1, 300 -> 2.
    func section(at seconds: Double) -> Int? {
        guard let starts = sections else { return nil }
        var found: Int?
        for (index, start) in starts.enumerated() where start <= seconds {
            found = index
        }
        return found
    }

    // True when `seconds` falls inside a singing stretch (start <= seconds < end).
    func isSinging(at seconds: Double) -> Bool {
        guard let stretches = singing else { return false }
        for stretch in stretches where stretch.count >= 2 {
            if stretch[0] <= seconds && seconds < stretch[1] { return true }
        }
        return false
    }
}

// The answer to GufyServerClient.voice(hash:).
enum VoiceFetch: Equatable {
    case ready(Data)  // the voice file's bytes
    case notYet       // the server is making it (409)
    case unknown      // the server has never seen the song (404)
}

// The Camelot wheel: code -> key name.
// 1A A♭ minor, 1B B major, 2A E♭ minor, 2B F♯ major, 3A B♭ minor, 3B D♭ major,
// 4A F minor, 4B A♭ major, 5A C minor, 5B E♭ major, 6A G minor, 6B B♭ major,
// 7A D minor, 7B F major, 8A A minor, 8B C major, 9A E minor, 9B G major,
// 10A B minor, 10B D major, 11A F♯ minor, 11B A major, 12A D♭ minor, 12B E major.
// Case-insensitive ("8a" works); anything else -> nil.
enum Camelot {
    private static let names: [String: String] = [
        "1A": "A♭ minor", "1B": "B major", "2A": "E♭ minor", "2B": "F♯ major",
        "3A": "B♭ minor", "3B": "D♭ major", "4A": "F minor", "4B": "A♭ major",
        "5A": "C minor", "5B": "E♭ major", "6A": "G minor", "6B": "B♭ major",
        "7A": "D minor", "7B": "F major", "8A": "A minor", "8B": "C major",
        "9A": "E minor", "9B": "G major", "10A": "B minor", "10B": "D major",
        "11A": "F♯ minor", "11B": "A major", "12A": "D♭ minor", "12B": "E major",
    ]

    static func keyName(_ code: String) -> String? {
        return names[code.trimmingCharacters(in: .whitespaces).uppercased()]
    }
}
