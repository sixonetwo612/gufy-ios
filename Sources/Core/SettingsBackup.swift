import CryptoKit
import Foundation

// Settings backup to the user's own Gufy server (phase 12 batch 7).
// The phone keeps one document on the server: `PUT /api/sync/phone?base=N` / `GET /api/sync/phone` (kind "phone",
// separate from the desktop player's "settings" document, which the phone never touches). The body is the plain JSON
// of a SettingsSnapshot. Rules that must always hold:
//  - Only keys `SettingsBackup.isCarried` accepts are captured or restored: preferences only. Never Plex or Gufy
//    addresses, tokens, account names, one-time flags, timestamps, caches or anything Apple keeps in UserDefaults.
//  - Values keep their type (Bool stays Bool, Int stays Int) across the JSON round trip.
//  - Restore never writes a value whose type differs from the one already stored under that key, and never applies a
//    snapshot from a newer format than this app knows.

enum SettingValue: Codable, Equatable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case strings([String])
    case data(Data)          // settings kept as encoded blobs (equalizer, edge visualizer, stem levels, pins)

    // JSON: {"b":true} {"i":3} {"d":0.5} {"s":"x"} {"a":["x","y"]} {"x":"<base64>"}
    private enum Key: String, CodingKey { case b, i, d, s, a, x }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        if let v = try box.decodeIfPresent(Bool.self, forKey: .b) { self = .bool(v); return }
        if let v = try box.decodeIfPresent(Int.self, forKey: .i) { self = .int(v); return }
        if let v = try box.decodeIfPresent(Double.self, forKey: .d) { self = .double(v); return }
        if let v = try box.decodeIfPresent(String.self, forKey: .s) { self = .string(v); return }
        if let v = try box.decodeIfPresent([String].self, forKey: .a) { self = .strings(v); return }
        if let v = try box.decodeIfPresent(Data.self, forKey: .x) { self = .data(v); return }
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown setting value"))
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        switch self {
        case .bool(let v): try box.encode(v, forKey: .b)
        case .int(let v): try box.encode(v, forKey: .i)
        case .double(let v): try box.encode(v, forKey: .d)
        case .string(let v): try box.encode(v, forKey: .s)
        case .strings(let v): try box.encode(v, forKey: .a)
        case .data(let v): try box.encode(v, forKey: .x)
        }
    }

    // The same case, whatever the value.
    func sameType(as other: SettingValue) -> Bool {
        switch (self, other) {
        case (.bool, .bool), (.int, .int), (.double, .double), (.string, .string), (.strings, .strings),
             (.data, .data): return true
        default: return false
        }
    }

    // The UserDefaults object for this value.
    var object: Any {
        switch self {
        case .bool(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .string(let v): return v
        case .strings(let v): return v
        case .data(let v): return v
        }
    }

    // A UserDefaults object as a value; nil for anything else (dictionaries, dates, mixed arrays).
    // Bools are told apart from numbers by their CoreFoundation type, because `as? Bool` also accepts 0 and 1.
    static func from(_ object: Any) -> SettingValue? {
        if let number = object as? NSNumber, !(object is String) {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            if CFNumberIsFloatType(number) { return .double(number.doubleValue) }
            return .int(number.intValue)
        }
        if let text = object as? String { return .string(text) }
        if let list = object as? [String] { return .strings(list) }
        if let blob = object as? Data { return .data(blob) }
        return nil
    }
}

struct SettingsSnapshot: Codable, Equatable {
    static let currentFormat = 1

    var format = SettingsSnapshot.currentFormat
    var savedAt: Int                     // seconds since 1970
    var values: [String: SettingValue]
}

enum SettingsBackup {
    static let serverKind = "phone"

    // Every UserDefaults key the backup carries. Preferences only (see the rules at the top of this file).
    static let keys: Set<String> = [
        "automix.enabled",
        "automix.gapless",
        "automix.long",
        "automix.style",
        "automix.mobileData",
        "downloads.quality",
        "downloads.mobileQuality",
        "downloads.mobileData",
        "downloads.offline",
        "downloads.keepMasks",
        "playbackQuality",
        "playback.crossfade",
        "playback.gapless",
        "playback.skipSilence",
        "playback.songsAhead",
        "playback.speed",
        "playback.keepPitch",
        "smartShuffle",
        "quick.softFadeSeconds",
        "quick.headphonesPlay",
        "quick.shakeShuffle",
        "library.gridColumns",
        "library.albumSort",
        "library.artistSort",
        "look.theme",
        "look.font",
        "look.flat",
        "look.coverTint",
        "look.skin",
        "look.skinFollowsEra",
        "look.skinByEra",
        "look.skinShuffle",
        "look.saver",
        "lyrics.size",
        "lyrics.font",
        "lyrics.align",
        "lyrics.wordHighlight",
        "lyrics.sounds",
        "lyricsOnline",
        "np.sideways",
        "np.background",
        "np.lyricLine",
        "head.gestures.on",
        "lock.fillScreen",
        "motion.inApp",
        "milk.preset",
        "milk.quality",
        "milk.changeEvery",
        "milk.changeOnDrop",
        "milk.favourites",
        "screensaver.on",
        "screensaver.onlyCharging",
        "screensaver.afterMinutes",
        "tv.visualizer",
        "stems.mobileData",
        "stems.stage.on",
        "stems.stage.wide",
        "stems.stage.lean",
        // Kept as encoded blobs (SettingValue.data).
        "eq.settings.v1",
        "edgeviz.settings.v1",
        "stems.levels.v1",
        "home.pinned",
        "suggest.held.v1",      // the songs held back from suggestions
        "smart.playlists.v1",   // smart playlists and playlist folders
        "liveActivity",
        "liveActivityClosesOnPause"
    ]
    // Keys starting with one of these are carried too (e.g. per-song settings).
    static let prefixes: [String] = ["lyrics.offset."]   // each song's lyric timing

    static func isCarried(_ key: String) -> Bool {
        return keys.contains(key) || prefixes.contains(where: { key.hasPrefix($0) })
    }

    // The carried settings stored now. Keys never set (still at their in-code default) are not in it.
    static func capture(from defaults: UserDefaults, now: Date,
                        carried: (String) -> Bool = SettingsBackup.isCarried) -> SettingsSnapshot {
        var values: [String: SettingValue] = [:]
        for (key, object) in defaults.dictionaryRepresentation() where carried(key) {
            if let value = SettingValue.from(object) { values[key] = value }
        }
        return SettingsSnapshot(savedAt: Int(now.timeIntervalSince1970), values: values)
    }

    // Writes a snapshot back. Returns how many settings were written. Skipped: a snapshot from a newer format (writes
    // nothing), keys not carried, and values whose type differs from the value stored under that key now.
    @discardableResult
    static func apply(_ snapshot: SettingsSnapshot, to defaults: UserDefaults,
                      carried: (String) -> Bool = SettingsBackup.isCarried) -> Int {
        guard snapshot.format <= SettingsSnapshot.currentFormat else { return 0 }
        var written = 0
        for key in snapshot.values.keys.sorted() where carried(key) {
            guard let value = snapshot.values[key] else { continue }
            if let existing = defaults.object(forKey: key) {
                guard let now = SettingValue.from(existing), now.sameType(as: value) else { continue }
                if now == value { continue }
            }
            defaults.set(value.object, forKey: key)
            written += 1
        }
        return written
    }

    static func encode(_ snapshot: SettingsSnapshot) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(snapshot)) ?? Data()
    }

    static func decode(_ data: Data) -> SettingsSnapshot? {
        return try? JSONDecoder().decode(SettingsSnapshot.self, from: data)
    }

    // Changes only when the values change (not savedAt): compare it with the last backed-up one to skip a backup.
    static func fingerprint(_ snapshot: SettingsSnapshot) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(snapshot.values)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
