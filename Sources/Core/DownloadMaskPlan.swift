import Foundation

// Pure rules for keeping the stem mixer's masks with downloaded songs (no files, no network).
// Unit tested in Tests/DownloadMaskPlanTests.swift.
//
// The masks live in <Downloads folder>/masks/<hash>-<rate>.gmb (same names as the cache in MaskStore).
// DownloadStore remembers, per downloaded song, which mask file it has, or a "not ready" note with a date.

// What the downloads folder knows about one song's masks.
enum MaskKeepState: Equatable {
    case kept            // the mask file is in the folder
    case notReadyRecent  // looked recently: the server has none (or the song could not be named): wait
    case missing         // not looked yet (or the "not ready" note is a day old)
}

// Everything that can stop the keeping of masks, gathered in one place.
struct MaskKeepGate: Equatable {
    var settingOn: Bool       // Settings > Downloads > "Keep stem mixer data"
    var signedIn: Bool        // signed in to the Gufy server
    var paused: Bool          // downloads wait (offline, offline mode, mobile data not allowed, Low Data Mode)
    var lowData: Bool         // Low Data Mode is on
    var notAllowed: Bool      // the server said 403 earlier in this app run

    var isOpen: Bool { settingOn && signedIn && !paused && !lowData && !notAllowed }
}

enum DownloadMaskPlan {
    // How long a "not ready" note counts.
    static let notReadyLifetime: TimeInterval = 24 * 3600

    // True when a "not ready" note written at `markedAt` is old enough to try again.
    static func noteExpired(markedAt: Date, now: Date) -> Bool {
        return now.timeIntervalSince(markedAt) >= notReadyLifetime
    }

    // The next song to fetch masks for, or nil when there is nothing to do or the gate is closed.
    // `candidates` are the downloaded songs in the order to try; `tried` holds songs already attempted in this app
    // run, so a failure is not retried in a loop.
    static func nextJob(candidates: [String], gate: MaskKeepGate, state: (String) -> MaskKeepState,
                        tried: Set<String>) -> String? {
        guard gate.isOpen else { return nil }
        for key in candidates {
            if tried.contains(key) { continue }
            if state(key) != .missing { continue }
            return key
        }
        return nil
    }
}
