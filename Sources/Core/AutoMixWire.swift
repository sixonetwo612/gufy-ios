import Foundation

// What the phone and the Gufy server say to each other about AutoMix blends.
//
// The server renders a blend from its own copy of the desktop player's engine and its own
// library files; the phone only names the two songs (by ContentHash) and plays the result.
// The server's engine copy can be older than the desktop's: the request below follows the
// SERVER's copy (gufy_server analyzer/render/engine, "v5p7" on 2026-12-01). When the server's
// engine is updated, a render fails with a reason that holds the server's own name for the
// blend; `AutoMixKey.serverName(fromReason:...)` reads it so the phone can ask again under it.

enum AutoMixEngine {
    // The engine version part of the blend's name: cache VERSION 5, planner revision 7.
    static let version = "v5p7"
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

    enum CodingKeys: String, CodingKey {
        case trimSilence = "trim_silence"
        case matchTempo = "match_tempo"
        case models
        case keyShift = "key_shift"
        case longBlends = "long_blends"
        case waysOut = "ways_out"
        case tightBeats = "tight_beats"
    }
}

// Advice from what the listener skipped. The phone always sends "no advice" (all five keys,
// which the server requires): {"avoid_lock":false,"most_stretch":1.0,"most_pulses":32,
// "avoid_key_shift":false,"avoid_long":false}. Its part of the blend's name is "free".
struct AutoMixAdvice: Codable, Equatable {
    var avoidLock = false
    var mostStretch = 1.0
    var mostPulses = 32
    var avoidKeyShift = false
    var avoidLong = false

    static let none = AutoMixAdvice()
    // "free" for no advice (all defaults). Anything else is not sent by the phone.
    var tag: String { self == .none ? "free" : "advised" }

    enum CodingKeys: String, CodingKey {
        case avoidLock = "avoid_lock"
        case mostStretch = "most_stretch"
        case mostPulses = "most_pulses"
        case avoidKeyShift = "avoid_key_shift"
        case avoidLong = "avoid_long"
    }
}

enum AutoMixKey {
    // The settings part of a blend's name:
    //   "<engine>_<rate>_<trim><tempo>_nokey_2<keyShift><long><waysOut><tight>_free_auto"
    // where each flag is 0 or 1, "2" says the server's own analysis was used, "nokey" says no
    // musical keys were given, "free" is no advice and "auto" is no hand-set mix points.
    // Example: defaults at 44100 -> "v5p7_44100_11_nokey_20001_free_auto".
    // With longBlends and keyShift on, matchTempo off, at 48000 -> "v5p7_48000_10_nokey_21101_free_auto".
    static func settings(rate: Int, options: AutoMixOptions, engine: String = AutoMixEngine.version) -> String {
        // TODO(core)
        return ""
    }

    // The whole name: "<outHash>_<inHash>_<settings>_1000" (1000 = both songs at the same gain).
    // Example: make(outHash: 32 x "0", inHash: 32 x "1", rate: 44100, options: .init()) ->
    // "00000000000000000000000000000000_11111111111111111111111111111111_v5p7_44100_11_nokey_20001_free_auto_1000"
    static func make(outHash: String, inHash: String, rate: Int, options: AutoMixOptions,
                     engine: String = AutoMixEngine.version) -> String {
        // TODO(core)
        return ""
    }

    // When the server's engine is another version it refuses the name with a reason like
    // "this engine names the blend <its name>, not <our name>: the server's copy of the engine is
    // another version of the player's". Gives <its name> when the reason has that form, the name
    // starts with "<outHash>_<inHash>_", and it only holds [A-Za-z0-9_.-] (67 to 400 characters).
    // Otherwise nil.
    static func serverName(fromReason reason: String, outHash: String, inHash: String) -> String? {
        // TODO(core)
        return nil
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

    // TODO(core): encode(to:) writing exactly: key, rate, earliest, position, in_duration
    // (number or null), options, keys (null), out_gain, in_gain, advice, cues (null),
    // out_name (""), in_name ("").
}

// The server's answer about a blend: POST /api/automix/render and GET .../wait.
struct AutoMixState: Decodable, Equatable {
    var state: String
    var reason: String?

    enum Kind: Equatable { case ready, queued, working, failed, unavailable, missing, other }
    // "ready", "queued", ... map to their case; anything else is .other.
    var kind: Kind {
        // TODO(core)
        return .other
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

    // TODO(core): init(from:) with the missing-key defaults above.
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
// FCOMMENT and FHCRC parts), inflates the raw deflate data with Apple's Compression framework
// (COMPRESSION_ZLIB is raw deflate), and uses the trailer's size to size the output.
// Throws .notGzip when the first two bytes are not 1f 8b, .badGzip when inflating fails.
enum Gzip {
    static func inflate(_ data: Data) throws -> Data {
        // TODO(core)
        throw AutoMixWireError.badGzip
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
        // TODO(core)
        throw AutoMixWireError.tooShort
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
        // TODO(core)
        return nil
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
        // TODO(core)
        return Data()
    }
}
