import Foundation

// The App Group folder the app shares with its widget extension (phase 5b part B).
// AltStore renames groups when it signs the app (it adds ".<TEAMID>") and lists the real
// ids under "ALTAppGroups" in Info.plist, so the id is read at runtime, never hard-coded.
enum SharedContainer {
    static let defaultGroupID = "group.xyz.gufy.player"

    // The group id to use, given an Info.plist dictionary.
    // ALTAppGroups ["group.xyz.gufy.player.ABCDE12345"] -> "group.xyz.gufy.player.ABCDE12345"
    // Several: the first that starts with defaultGroupID, else the first one.
    // Missing, empty or not an array of strings -> defaultGroupID.
    static func groupID(info: [String: Any]?) -> String {
        guard let ids = info?["ALTAppGroups"] as? [String], !ids.isEmpty else { return defaultGroupID }
        return ids.first(where: { $0.hasPrefix(defaultGroupID) }) ?? ids[0]
    }

    // The shared folder, or nil when the app was not signed with the group (simulator, CI).
    static var url: URL? {
        return FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: groupID(info: Bundle.main.infoDictionary))
    }

    // One log line written at launch, e.g. "app group: id=group.xyz.gufy.player.ABCDE12345 container=ok"
    // (container=none when `url` is nil). The id is not a secret, but nothing else is logged.
    static func launchLogLine() -> String {
        let id = groupID(info: Bundle.main.infoDictionary)
        return "app group: id=\(id) container=\(url == nil ? "none" : "ok")"
    }
}
