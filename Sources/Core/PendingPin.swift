import Foundation

// The two kinds of sign-in PIN plex.tv hands out.
enum PinKind: String, Codable {
    // A long code that goes inside the link to Plex's approve page (the normal way).
    case strong
    // A short 4-character code the user types on plex.tv/link (the fallback).
    case code
}

// A sign-in PIN that is still waiting for the user to approve it on plex.tv.
// It is saved (without any token) so that if iOS closes the app while the
// user is on the Plex page, the next launch keeps waiting on the same PIN.
struct PendingPin: Codable, Equatable {
    let id: Int
    let code: String
    let created: Date
    var kind: PinKind = .strong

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

// Reading a saved PIN. PINs saved by older builds have no kind: those were strong ones.
extension PendingPin {
    enum CodingKeys: String, CodingKey {
        case id, code, created, kind
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(Int.self, forKey: .id)
        code = try values.decode(String.self, forKey: .code)
        created = try values.decode(Date.self, forKey: .created)
        kind = try values.decodeIfPresent(PinKind.self, forKey: .kind) ?? .strong
    }
}
