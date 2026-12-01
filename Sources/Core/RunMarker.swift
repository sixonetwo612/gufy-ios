import Foundation

// Notices when the last run of the app did not end cleanly (a crash, or iOS closed it).
// A flag is set when the app is in use and cleared when it goes to the background. If the
// flag is still set at the next launch, that is written to the log.
// The flag is left set when the app goes to the background while music is playing,
// because the app keeps running then; so a later kill in the background is noticed too.
enum RunMarker {
    static let key = "runInProgress"

    // Call once at launch. Returns true when the previous run did not end cleanly.
    @discardableResult
    static func appLaunched(defaults: UserDefaults = .standard, log: Log = .shared, build: String = "") -> Bool {
        let unclean = defaults.bool(forKey: key)
        log.write("app launch build=\(build)")
        if unclean {
            log.write("previous run did not exit cleanly (crash, or closed by iOS in the background)")
        }
        defaults.set(true, forKey: key)
        return unclean
    }

    // The app came to the front again.
    static func appBecameActive(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: key)
    }

    // The app went to the background. Nothing is cleared while music keeps playing.
    static func appWentToBackground(playing: Bool, defaults: UserDefaults = .standard) {
        if !playing { defaults.set(false, forKey: key) }
    }
}
