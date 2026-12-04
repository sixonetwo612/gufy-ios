import Foundation

// Notices when the last run of the app did not end cleanly (a crash, or iOS closed it).
// A flag is set when the app is in use and cleared when it goes to the background. If the
// flag is still set at the next launch, that is written to the log.
// The flag is left set when the app goes to the background while music is playing,
// because the app keeps running then; so a later kill in the background is noticed too.
enum RunMarker {
    static let key = "runInProgress"
    // When the app last went to the background, and whether music was playing. Cleared when it comes back.
    // If it is still there at the next launch, the app was closed while in the background
    // (by iOS, or swiped away); the log then says how long it had been there.
    static let backgroundKey = "lastBackgroundAt"
    static let backgroundPlayingKey = "lastBackgroundPlaying"

    // Call once at launch. Returns true when the previous run did not end cleanly.
    @discardableResult
    static func appLaunched(defaults: UserDefaults = .standard, log: Log = .shared, build: String = "") -> Bool {
        let unclean = defaults.bool(forKey: key)
        log.write("app launch build=\(build)")
        if unclean {
            log.write("previous run did not exit cleanly (crash, or closed by iOS in the background)")
        }
        defaults.set(true, forKey: key)
        if let line = backgroundLine(defaults: defaults, now: Date()) { log.write(line) }
        defaults.removeObject(forKey: backgroundKey)
        defaults.removeObject(forKey: backgroundPlayingKey)
        return unclean
    }

    // Text for the log when the last run ended in the background; nil when it did not.
    static func backgroundLine(defaults: UserDefaults, now: Date) -> String? {
        guard let at = defaults.object(forKey: backgroundKey) as? Double else { return nil }
        let playing = defaults.bool(forKey: backgroundPlayingKey)
        let seconds = max(0, Int(now.timeIntervalSince1970 - at))
        let state = playing ? "playing" : "paused"
        return "previous run ended in the background (\(state)), it went there \(seconds)s before this launch: closed by iOS or swiped away"
    }

    // The app came to the front again.
    static func appBecameActive(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: key)
        defaults.removeObject(forKey: backgroundKey)
        defaults.removeObject(forKey: backgroundPlayingKey)
    }

    // The app went to the background. Nothing is cleared while music keeps playing.
    static func appWentToBackground(playing: Bool, defaults: UserDefaults = .standard, now: Date = Date()) {
        if !playing { defaults.set(false, forKey: key) }
        defaults.set(now.timeIntervalSince1970, forKey: backgroundKey)
        defaults.set(playing, forKey: backgroundPlayingKey)
    }
}
