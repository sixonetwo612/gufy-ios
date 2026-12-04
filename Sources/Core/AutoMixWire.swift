import Foundation

// What the phone and the Gufy server say to each other about AutoMix blends.
//
// The server renders a blend from its own copy of the desktop player's engine and its own
// library files; the phone only names the two songs (by ContentHash) and plays the result.
// The server's engine copy can be older than the desktop's: the request below follows the
// SERVER's copy (gufy_server analyzer/render/engine, "v7p10" on 2026-12-02). When the server's
// engine is updated, a render fails with a reason that holds the server's own name for the
// blend; `AutoMixKey.serverName(fromReason:...)` reads it so the phone can ask again under it.

enum AutoMixEngine {
    // The engine version part of the blend's name: cache VERSION 7, planner revision 10.
    static let version = "v7p10"
    // The render starts this long before the moment it takes over from the outgoing song; its
    // first frames hold the outgoing song's own audio from `outStart`.
    static let preroll = 0.25
    // The only rates the server renders at. The phone prefers 48000, then 44100.
    static let rates = [44100, 48000, 88200, 96000]
    static let preferredRates = [48000, 44100]
}

// The blend options, as the server's engine reads them. Encoded with exactly these JSON keys.
// The defaults are the desktop player's defaults.
struct AutoMixOptions: Codable, Equatable {
    var trimSilence = true
    var matchTempo = true
    var models = false
    var keyShift = false
    var longBlends = false
    var waysOut = false
    var tightBeats = true
    var autoTrade = false

    enum CodingKeys: String, CodingKey {
        case trimSilence = "trim_silence"
        case matchTempo = "match_tempo"
        case models
        case keyShift = "key_shift"
        case longBlends = "long_blends"
        case waysOut = "ways_out"
        case tightBeats = "tight_beats"
        case autoTrade = "auto_trade"
    }
}

// Old saved options have no "auto_trade": read it as off.
extension AutoMixOptions {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        trimSilence = try c.decodeIfPresent(Bool.self, forKey: .trimSilence) ?? trimSilence
        matchTempo = try c.decodeIfPresent(Bool.self, forKey: .matchTempo) ?? matchTempo
        models = try c.decodeIfPresent(Bool.self, forKey: .models) ?? models
        keyShift = try c.decodeIfPresent(Bool.self, forKey: .keyShift) ?? keyShift
        longBlends = try c.decodeIfPresent(Bool.self, forKey: .longBlends) ?? longBlends
        waysOut = try c.decodeIfPresent(Bool.self, forKey: .waysOut) ?? waysOut
        tightBeats = try c.decodeIfPresent(Bool.self, forKey: .tightBeats) ?? tightBeats
        autoTrade = try c.decodeIfPresent(Bool.self, forKey: .autoTrade) ?? autoTrade
    }
}

// Advice from what the listener skipped. The phone always sends "no advice" (all six keys,
// which the server requires): {"avoid_lock":false,"most_stretch":1.0,"most_pulses":32,
// "avoid_key_shift":false,"avoid_long":false,"avoid_trade":false}. Its part of the blend's name is "free".
struct AutoMixAdvice: Codable, Equatable {
    var avoidLock = false
    var mostStretch = 1.0
    var mostPulses = 32
    var avoidKeyShift = false
    var avoidLong = false
    var avoidTrade = false

    static let none = AutoMixAdvice()
    // "free" for no advice (all defaults); otherwise the server's own form.
    var tag: String {
        if self == .none { return "free" }
        func bit(_ on: Bool) -> String { on ? "1" : "0" }
        var text = bit(avoidLock) + bit(avoidKeyShift) + "_\(Int((mostStretch * 100).rounded()))_\(mostPulses)"
        if avoidLong { text += "_nl" }
        if avoidTrade { text += "_nt" }
        return text
    }

    enum CodingKeys: String, CodingKey {
        case avoidLock = "avoid_lock"
        case mostStretch = "most_stretch"
        case mostPulses = "most_pulses"
        case avoidKeyShift = "avoid_key_shift"
        case avoidLong = "avoid_long"
        case avoidTrade = "avoid_trade"
    }
}

// Old saved advice has no "avoid_trade": read it as off.
extension AutoMixAdvice {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        avoidLock = try c.decodeIfPresent(Bool.self, forKey: .avoidLock) ?? avoidLock
        mostStretch = try c.decodeIfPresent(Double.self, forKey: .mostStretch) ?? mostStretch
        mostPulses = try c.decodeIfPresent(Int.self, forKey: .mostPulses) ?? mostPulses
        avoidKeyShift = try c.decodeIfPresent(Bool.self, forKey: .avoidKeyShift) ?? avoidKeyShift
        avoidLong = try c.decodeIfPresent(Bool.self, forKey: .avoidLong) ?? avoidLong
        avoidTrade = try c.decodeIfPresent(Bool.self, forKey: .avoidTrade) ?? avoidTrade
    }
}

enum AutoMixKey {
    // The settings part of a blend's name:
    //   "<engine>_<rate>_<trim><tempo>_nokey_2<keyShift><long><waysOut><tight><autoTrade>_free_auto"
    // where each flag is 0 or 1, "2" says the server's own analysis was used, "nokey" says no
    // musical keys were given, "free" is no advice and "auto" is no hand-set mix points.
    // Example: defaults at 44100 -> "v7p10_44100_11_nokey_200010_free_auto".
    // With longBlends and keyShift on, matchTempo off, at 48000 -> "v7p10_48000_10_nokey_211010_free_auto".
    static func settings(rate: Int, options: AutoMixOptions, engine: String = AutoMixEngine.version) -> String {
        func bit(_ on: Bool) -> String { on ? "1" : "0" }
        let first = bit(options.trimSilence) + bit(options.matchTempo)
        let second = bit(options.keyShift) + bit(options.longBlends) + bit(options.waysOut) + bit(options.tightBeats) + bit(options.autoTrade)
        return "\(engine)_\(rate)_\(first)_nokey_2\(second)_\(AutoMixAdvice.none.tag)_auto"
    }

    // The whole name: "<outHash>_<inHash>_<settings>_1000" (1000 = both songs at the same gain).
    // Example: make(outHash: 32 x "0", inHash: 32 x "1", rate: 44100, options: .init()) ->
    // "00000000000000000000000000000000_11111111111111111111111111111111_v7p10_44100_11_nokey_200010_free_auto_1000"
    static func make(outHash: String, inHash: String, rate: Int, options: AutoMixOptions,
                     engine: String = AutoMixEngine.version) -> String {
        return "\(outHash)_\(inHash)_\(settings(rate: rate, options: options, engine: engine))_1000"
    }

    // When the server's engine is another version it refuses the name with a reason like
    // "this engine names the blend <its name>, not <our name>: the server's copy of the engine is
    // another version of the player's". Gives <its name> when the reason has that form, the name
    // starts with "<outHash>_<inHash>_", and it only holds [A-Za-z0-9_.-] (67 to 400 characters).
    // Otherwise nil.
    static func serverName(fromReason reason: String, outHash: String, inHash: String) -> String? {
        let start = "this engine names the blend "
        guard let startRange = reason.range(of: start) else { return nil }
        let rest = reason[startRange.upperBound...]
        guard let endRange = rest.range(of: ", not ") else { return nil }
        let name = String(rest[..<endRange.lowerBound])
        guard name.hasPrefix("\(outHash)_\(inHash)_") else { return nil }
        guard name.count >= 67, name.count <= 400 else { return nil }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-")
        guard name.allSatisfy({ allowed.contains($0) }) else { return nil }
        return name
    }
}

// The body of POST /api/automix/render. The server refuses unknown keys and wants all 13 keys
// present: `in_duration`, `keys` and `cues` are sent as JSON null when not known (never left
// out). `keys` and `cues` are always null from the phone. The names are always "" so no song
// name reaches the server's report files. Gains are always 1.0.
struct AutoMixAsk: Encodable, Equatable {
    var key: String
    var rate: Int
    // Seconds into the outgoing song: the earliest the blend may start, and the playhead now.
    var earliest: Double
    var position: Double
    // The incoming song's length in seconds, or nil.
    var inDuration: Double?
    var options: AutoMixOptions
    var advice: AutoMixAdvice = .none
    var outGain = 1.0
    var inGain = 1.0

    private enum CodingKeys: String, CodingKey {
        case key, rate, earliest, position
        case inDuration = "in_duration"
        case options, keys
        case outGain = "out_gain"
        case inGain = "in_gain"
        case advice, cues
        case outName = "out_name"
        case inName = "in_name"
    }

    // Writes all 13 keys, with null where the server wants null.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(rate, forKey: .rate)
        try c.encode(earliest, forKey: .earliest)
        try c.encode(position, forKey: .position)
        if let length = inDuration {
            try c.encode(length, forKey: .inDuration)
        } else {
            try c.encodeNil(forKey: .inDuration)
        }
        try c.encode(options, forKey: .options)
        try c.encodeNil(forKey: .keys)
        try c.encode(outGain, forKey: .outGain)
        try c.encode(inGain, forKey: .inGain)
        try c.encode(advice, forKey: .advice)
        try c.encodeNil(forKey: .cues)
        try c.encode("", forKey: .outName)
        try c.encode("", forKey: .inName)
    }
}

// The server's answer about a blend: POST /api/automix/render and GET .../wait.
struct AutoMixState: Decodable, Equatable {
    var state: String
    var reason: String?

    enum Kind: Equatable { case ready, queued, working, failed, unavailable, missing, other }
    // "ready", "queued", ... map to their case; anything else is .other.
    var kind: Kind {
        switch state {
        case "ready": return .ready
        case "queued": return .queued
        case "working": return .working
        case "failed": return .failed
        case "unavailable": return .unavailable
        case "missing": return .missing
        default: return .other
        }
    }
}

// The server's answer about one song's analysis: POST /api/analysis/lookup (a list),
// POST /api/analysis/request and GET /api/analysis/{hash}/wait (one each).
// JSON keys: "hash", "state", "ready", "rates" (may be missing), "reason" (may be missing),
// "needs_upload" (may be missing, false then).
struct AnalysisKnown: Decodable, Equatable {
    var hash: String
    var state: String
    var ready: Bool
    var rates: [Int]
    var reason: String?
    var needsUpload: Bool

    private enum CodingKeys: String, CodingKey {
        case hash, state, ready, rates, reason
        case needsUpload = "needs_upload"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hash = try c.decode(String.self, forKey: .hash)
        state = try c.decode(String.self, forKey: .state)
        ready = try c.decode(Bool.self, forKey: .ready)
        rates = try c.decodeIfPresent([Int].self, forKey: .rates) ?? []
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        needsUpload = try c.decodeIfPresent(Bool.self, forKey: .needsUpload) ?? false
    }

    init(hash: String, state: String, ready: Bool, rates: [Int] = [], reason: String? = nil, needsUpload: Bool = false) {
        self.hash = hash; self.state = state; self.ready = ready; self.rates = rates
        self.reason = reason; self.needsUpload = needsUpload
    }

    // Still being worked on: "queued" or "working".
    var isBusy: Bool { state == "queued" || state == "working" }
}

enum AutoMixWireError: Error, Equatable {
    case notGzip
    case badGzip
    case tooShort
}

// gzip (RFC 1952) as the server's flate2 writes it. Reads the header (with any FEXTRA, FNAME,
// FCOMMENT and FHCRC parts), inflates the raw deflate data with our own decoder (Inflate.swift; Apple's
// Compression framework returned wrong results on the iOS 18 simulator), and checks the
// trailer's size and CRC32.
// Throws .notGzip when the first two bytes are not 1f 8b, .badGzip when inflating or a check fails.
enum Gzip {
    static func inflate(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count >= 2, bytes[0] == 0x1f, bytes[1] == 0x8b else { throw AutoMixWireError.notGzip }
        // Header (10 bytes), trailer (8 bytes) and at least nothing between them.
        guard bytes.count >= 18, bytes[2] == 8 else { throw AutoMixWireError.badGzip }
        let flags = bytes[3]
        var pos = 10
        if flags & 0x04 != 0 {
            guard pos + 2 <= bytes.count else { throw AutoMixWireError.badGzip }
            let length = Int(bytes[pos]) | (Int(bytes[pos + 1]) << 8)
            pos += 2 + length
        }
        // FNAME (0x08) and FCOMMENT (0x10): text ending in a zero byte.
        for flag: UInt8 in [0x08, 0x10] where flags & flag != 0 {
            while pos < bytes.count && bytes[pos] != 0 { pos += 1 }
            pos += 1
        }
        if flags & 0x02 != 0 { pos += 2 }
        let end = bytes.count - 8
        guard pos <= end else { throw AutoMixWireError.badGzip }
        // Trailer: CRC32 of the original data, then its size, both little-endian.
        var crc: UInt32 = 0
        var size = 0
        for i in 0..<4 {
            crc |= UInt32(bytes[end + i]) << UInt32(8 * i)
            size |= Int(bytes[end + 4 + i]) << (8 * i)
        }
        // A sanity limit: a blend entry or its audio is never anywhere near this big.
        guard size <= 1_500_000_000 else { throw AutoMixWireError.badGzip }
        // Our own small decoder (the entry is tiny), so the unpacking is the same everywhere.
        let body = Array(bytes[pos..<end])
        let out: [UInt8]
        do {
            out = try Inflate.raw(body, expectedSize: size)
        } catch {
            throw AutoMixWireError.badGzip
        }
        guard out.count == size, CRC32.checksum(out) == crc else { throw AutoMixWireError.badGzip }
        return Data(out)
    }
}

// The start of the server's entry.bin for a finished blend: gzip around bincode 1.3 (fixed
// 8-byte little-endian integers). Only the first 24 bytes matter: join_frames (u64),
// resume_frame (u64), out_start (f64). Everything after them is ignored.
struct AutoMixEntry: Equatable {
    // How many of the render's LAST frames already hold the incoming song (where the two agree).
    var joinFrames: Int
    // The incoming song's own frame (at the render's rate) that plays at the render's frame
    // `renderFrames - joinFrames`.
    var resumeFrame: Int
    // Seconds into the outgoing song that the render's first frame matches.
    var outStart: Double

    // Throws .tooShort when the inflated bytes are under 24, or a Gzip error.
    static func decode(gzipped: Data) throws -> AutoMixEntry {
        let bytes = [UInt8](try Gzip.inflate(gzipped))
        guard bytes.count >= 24 else { throw AutoMixWireError.tooShort }
        func word(_ at: Int) -> UInt64 {
            var value: UInt64 = 0
            for i in 0..<8 { value |= UInt64(bytes[at + i]) << UInt64(8 * i) }
            return value
        }
        return AutoMixEntry(joinFrames: Int(truncatingIfNeeded: word(0)),
                            resumeFrame: Int(truncatingIfNeeded: word(8)),
                            outStart: Double(bitPattern: word(16)))
    }
}

// Where to cut. The phone plays: the outgoing song up to `outgoingEnd`, then render frames
// [fromFrame, toFrame), then the incoming song from `incomingFrom` on. The render's first
// `preroll` is skipped (it only repeats the outgoing song while the engine's filters settle),
// and the cut into the incoming song is in the middle of the last `joinFrames`, where the
// render and the song hold the same audio.
struct BlendSplice: Equatable {
    var outgoingEnd: Double   // seconds into the outgoing song = outStart + preroll
    var fromFrame: Int        // = round(preroll * rate)
    var toFrame: Int          // = renderFrames - joinFrames / 2 (integer division)
    var incomingFrom: Double  // seconds = (resumeFrame + (joinFrames - joinFrames / 2)) / rate
    var rate: Int

    // Seconds of render that play: (toFrame - fromFrame) / rate.
    var blendSeconds: Double { Double(toFrame - fromFrame) / Double(rate) }
    // Add to a time in the blend-then-incoming item to get the incoming song's own time.
    var incomingOffset: Double { incomingFrom - blendSeconds }

    // nil when the numbers cannot be played: renderFrames <= 0, joinFrames < 0 or > renderFrames,
    // resumeFrame < 0, outStart < 0 or not finite, toFrame <= fromFrame, outgoingEnd >=
    // outgoingDuration - 0.05 (when known), or incomingFrom >= incomingDuration - 1 (when known).
    //
    // Example 1: rate 44100, renderFrames 441000, joinFrames 1323, resumeFrame 352800,
    // outStart 180.0, outgoingDuration 200, incomingDuration 240 ->
    //   outgoingEnd 180.25, fromFrame 11025, toFrame 440339, incomingFrom 353462/44100
    //   (8.015011337868481), blendSeconds 429314/44100 (9.73501133786848),
    //   incomingOffset about -1.72.
    // Example 2: rate 48000, renderFrames 960000, joinFrames 1440, resumeFrame 1440007,
    // outStart 61.5, durations unknown -> outgoingEnd 61.75, fromFrame 12000, toFrame 959280,
    //   incomingFrom 1440727/48000 (30.01514583333333), blendSeconds 19.735,
    //   incomingOffset about 10.280145833.
    // Example 3: example 1 with outgoingDuration 180.2 -> nil.
    static func make(entry: AutoMixEntry, renderFrames: Int, rate: Int,
                     outgoingDuration: Double?, incomingDuration: Double?) -> BlendSplice? {
        let join = entry.joinFrames
        guard renderFrames > 0, rate > 0, join >= 0, join <= renderFrames else { return nil }
        guard entry.resumeFrame >= 0, entry.outStart.isFinite, entry.outStart >= 0 else { return nil }
        let outgoingEnd = entry.outStart + AutoMixEngine.preroll
        let fromFrame = Int((AutoMixEngine.preroll * Double(rate)).rounded())
        let toFrame = renderFrames - join / 2
        guard toFrame > fromFrame else { return nil }
        if let length = outgoingDuration, outgoingEnd >= length - 0.05 { return nil }
        let incomingFrom = Double(entry.resumeFrame + (join - join / 2)) / Double(rate)
        if let length = incomingDuration, incomingFrom >= length - 1 { return nil }
        return BlendSplice(outgoingEnd: outgoingEnd, fromFrame: fromFrame, toFrame: toFrame,
                           incomingFrom: incomingFrom, rate: rate)
    }
}

// A WAV file of part of the server's raw blend audio (interleaved stereo 32-bit float,
// little-endian, 8 bytes a frame, no header), for AVFoundation to play.
// Layout (little-endian): "RIFF", u32 (file size - 8), "WAVE",
//   "fmt ", u32 16, u16 3 (IEEE float), u16 2 channels, u32 rate, u32 rate*8, u16 8, u16 32,
//   "fact", u32 4, u32 frame count,
//   "data", u32 frame count * 8, then the frames.
// That is a 56-byte header. Frames [fromFrame, toFrame) of `pcm`, clamped to what `pcm` holds
// (a trailing partial frame is ignored); an empty range gives a header with 0 frames.
enum BlendWAV {
    static let headerSize = 56

    static func make(pcm: Data, rate: Int, fromFrame: Int, toFrame: Int) -> Data {
        let total = pcm.count / 8
        let from = min(max(fromFrame, 0), total)
        let to = min(max(toFrame, from), total)
        let frames = to - from
        let dataBytes = frames * 8

        var out = Data()
        out.reserveCapacity(headerSize + dataBytes)
        func text(_ s: String) { out.append(contentsOf: Array(s.utf8)) }
        func u32(_ v: Int) {
            let n = UInt32(truncatingIfNeeded: v)
            out.append(contentsOf: [UInt8(n & 0xff), UInt8((n >> 8) & 0xff), UInt8((n >> 16) & 0xff), UInt8((n >> 24) & 0xff)])
        }
        func u16(_ v: Int) {
            out.append(contentsOf: [UInt8(v & 0xff), UInt8((v >> 8) & 0xff)])
        }
        text("RIFF"); u32(headerSize + dataBytes - 8); text("WAVE")
        text("fmt "); u32(16); u16(3); u16(2); u32(rate); u32(rate * 8); u16(8); u16(32)
        text("fact"); u32(4); u32(frames)
        text("data"); u32(dataBytes)
        if dataBytes > 0 {
            let start = pcm.startIndex + from * 8
            out.append(pcm[start..<(start + dataBytes)])
        }
        return out
    }
}

// One song from POST /api/analysis/features: its Plex file path and the server's hash for it.
// The server also sends bpm and features; they are ignored here.
struct FeatureHash: Equatable {
    let file: String
    let hash: String
}

extension FeatureHash: Decodable {
    private enum Keys: String, CodingKey { case file, sound }
    private struct Sound: Decodable { let hash: String? }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Keys.self)
        file = try box.decode(String.self, forKey: .file)
        // A song without a hash (or without "sound") counts as unknown.
        let sound = try? box.decodeIfPresent(Sound.self, forKey: .sound)
        hash = sound?.hash ?? ""
    }
}

// The whole answer: {"songs":[...]}.
struct FeaturesAnswer: Decodable {
    let songs: [FeatureHash]
}
