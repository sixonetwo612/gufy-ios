import Foundation
import AVFoundation

// How the listener left the song that a transition led into. Used to work out the event's outcome.
// `at` is seconds into that next song.
enum NextSongLeave: Equatable {
    case skipped(at: Double)      // next, jump, shake, play something else, remove it
    case previous(at: Double)     // the previous button went back
    case playedOut                // it reached its own end or its own transition
    case stopped(at: Double)      // playback stopped or the queue was cleared
}

// What happened after a transition. The words are the server's.
enum TransitionOutcome: String, Codable, Equatable {
    case pending
    case kept
    case skippedDuring = "skipped_during"
    case skippedEarly = "skipped_early"
    case playedOut = "played_out"
    case replayed

    var isSkip: Bool { self == .skippedDuring || self == .skippedEarly }
}

// One song-to-song transition, exactly as the Gufy server's /api/automix/transitions takes it.
// The server refuses a whole batch when one event is wrong, so `make` fixes what it can and
// returns nil otherwise, and `isValid` repeats every server rule.
struct AutoMixTransition: Codable, Equatable {
    var id: String
    var device: String
    var app: String
    var at: Int
    var fromSong: String
    var toSong: String
    var planId: String?
    var engine: String
    var preset: String?
    var kind: String
    var bars: Double?
    var seconds: Double
    var tempoChange: Double?
    var keyRelation: String?
    var confidence: Double?
    var fallback: Bool
    var source: String
    var route: String?
    var context: String
    var shuffle: Bool
    var outcome: TransitionOutcome
    var thumb: Int?
    var skipAfter: Double?
    var noLearn: Bool

    enum CodingKeys: String, CodingKey {
        case id, device, app, at, engine, preset, kind, bars, seconds, confidence, fallback, source, route
        case context, shuffle, outcome, thumb
        case fromSong = "from_song"
        case toSong = "to_song"
        case planId = "plan_id"
        case tempoChange = "tempo_change"
        case keyRelation = "key_relation"
        case skipAfter = "skip_after"
        case noLearn = "no_learn"
    }

    static let oldestSeconds = 30 * 86_400
    static let aheadSeconds = 300
    static let contexts = ["album", "playlist", "library", "radio", "other"]
    static let sources = ["server", "device"]
    // After this many seconds past the end of the transition, leaving the song is no longer "early".
    static let earlySeconds = 10.0

    // MARK: rules

    // 32 lowercase hex characters.
    static func isHash(_ text: String) -> Bool {
        text.utf8.count == 32 && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    // ASCII letters, digits and . _ : - ; 1 to `most` characters.
    static func isToken(_ text: String, most: Int) -> Bool {
        guard !text.isEmpty, text.utf8.count <= most else { return false }
        return text.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122)
                || $0 == 46 || $0 == 95 || $0 == 58 || $0 == 45
        }
    }

    // 1 to 64 characters of ASCII letters, digits, _ and -.
    static func isDevice(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf8.count <= 64 else { return false }
        return text.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 95 || $0 == 45
        }
    }

    static func atInWindow(_ at: Int, now: Int) -> Bool {
        at >= now - oldestSeconds && at <= now + aheadSeconds
    }

    private static func inRange(_ value: Double, _ low: Double, _ high: Double) -> Bool {
        value.isFinite && value >= low && value <= high
    }

    // True when the server would accept this event.
    func isValid(now: Int) -> Bool {
        guard UUID(uuidString: id) != nil else { return false }
        guard Self.isDevice(device), app == "ios" else { return false }
        guard Self.atInWindow(at, now: now) else { return false }
        guard Self.isHash(fromSong), Self.isHash(toSong) else { return false }
        if let value = planId, !Self.isToken(value, most: 64) { return false }
        guard Self.isToken(engine, most: 40), Self.isToken(kind, most: 40) else { return false }
        if let value = preset, !Self.isToken(value, most: 40) { return false }
        if let value = bars, !Self.inRange(value, 0, 64) { return false }
        guard Self.inRange(seconds, 0, 120) else { return false }
        if let value = tempoChange, !Self.inRange(value, -50, 50) { return false }
        if let value = keyRelation, !Self.isToken(value, most: 24) { return false }
        if let value = confidence, !Self.inRange(value, 0, 1) { return false }
        guard Self.sources.contains(source) else { return false }
        if let value = route, !Self.isToken(value, most: 24) { return false }
        guard Self.contexts.contains(context) else { return false }
        if let value = thumb, value != -1 && value != 1 { return false }
        if let value = skipAfter {
            guard outcome.isSkip, Self.inRange(value, 0, 21_600) else { return false }
        }
        return true
    }

    // MARK: making one

    // Builds an event and fixes small problems (numbers are clamped, a bad optional text is left out).
    // Returns nil when a required field cannot be made valid: a bad hash or device, a time outside the window.
    static func make(id: String = UUID().uuidString.lowercased(), device: String, at: Int,
                     fromSong: String, toSong: String, planId: String? = nil, engine: String,
                     preset: String? = nil, kind: String, bars: Double? = nil, seconds: Double,
                     tempoChange: Double? = nil, keyRelation: String? = nil, confidence: Double? = nil,
                     fallback: Bool, source: String, route: String? = nil, context: String,
                     shuffle: Bool, outcome: TransitionOutcome = .pending, skipAfter: Double? = nil,
                     now: Int) -> AutoMixTransition? {
        let secs = seconds.isFinite ? min(max(seconds, 0), 120) : 0
        func token(_ text: String?, _ most: Int) -> String? {
            guard let text = text, isToken(text, most: most) else { return nil }
            return text
        }
        func clamped(_ value: Double?, _ low: Double, _ high: Double) -> Double? {
            guard let value = value, value.isFinite else { return nil }
            return min(max(value, low), high)
        }
        let event = AutoMixTransition(
            id: id, device: device, app: "ios", at: at, fromSong: fromSong, toSong: toSong,
            planId: token(planId, 64), engine: engine, preset: token(preset, 40), kind: kind,
            bars: clamped(bars, 0, 64), seconds: (secs * 100).rounded() / 100,
            tempoChange: clamped(tempoChange, -50, 50), keyRelation: token(keyRelation, 24),
            confidence: clamped(confidence, 0, 1), fallback: fallback, source: source,
            route: token(route, 24), context: context, shuffle: shuffle, outcome: outcome, thumb: nil,
            skipAfter: outcome.isSkip ? clamped(skipAfter, 0, 21_600) : nil, noLearn: false)
        return event.isValid(now: now) ? event : nil
    }

    // MARK: the outcome

    // What the listener's behaviour says about a transition. `end` is how many seconds into the next
    // song the transition finished (0 for a cut or gapless join). Returns nil when nothing is known yet
    // (the event stays pending and is not sent again).
    static func outcome(for leave: NextSongLeave, transitionEndsAt end: Double) -> (TransitionOutcome, skipAfter: Double?)? {
        let cut = max(0, end)
        switch leave {
        case .skipped(let at):
            let p = max(0, at)
            if p < cut { return (.skippedDuring, p) }
            if p < cut + earlySeconds { return (.skippedEarly, p) }
            return (.kept, nil)
        case .previous:
            return (.replayed, nil)
        case .playedOut:
            return (.playedOut, nil)
        case .stopped(let at):
            return max(0, at) >= cut + earlySeconds ? (.kept, nil) : nil
        }
    }

    // The output route word for the server.
    static func route(for port: AVAudioSession.Port?) -> String {
        guard let port = port else { return "other" }
        switch port {
        case .builtInSpeaker, .builtInReceiver: return "speaker"
        case .headphones, .usbAudio: return "headphones"
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: return "bluetooth"
        case .airPlay: return "airplay"
        case .carAudio: return "carplay"
        default: return "other"
        }
    }
}
