import Foundation

// A sign-in PIN that is still waiting for the user to approve it on plex.tv.
// It is saved (without any token) so that if iOS closes the app while the
// user is on the Plex page, the next launch keeps waiting on the same PIN.
struct PendingPin: Codable, Equatable {
    let id: Int
    let code: String
    let created: Date

    // Plex PINs stop working after about 15 minutes.
    static let lifetime: TimeInterval = 15 * 60
    static let defaultsKey = "pendingPlexPin"

    // True once the PIN is too old to be approved (or its time is nonsense).
    func isExpired(now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(created)
        return age >= PendingPin.lifetime || age < -60
    }

    // Saves it in the app's settings (not the Keychain: it is not a secret).
    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: PendingPin.defaultsKey)
        }
    }

    // The saved PIN, if there is one that has not run out. A run-out one is deleted.
    static func load(from defaults: UserDefaults = .standard, now: Date = Date()) -> PendingPin? {
        guard let data = defaults.data(forKey: defaultsKey),
              let pin = try? JSONDecoder().decode(PendingPin.self, from: data) else { return nil }
        if pin.isExpired(now: now) {
            clear(from: defaults)
            return nil
        }
        return pin
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
