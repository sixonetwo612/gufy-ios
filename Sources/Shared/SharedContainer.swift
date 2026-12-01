import Foundation

// The App Group folder the app shares with its widget extension (phase 5b part B).
// AltStore renames groups when it signs the app (it adds ".<TEAMID>") and lists the real
// ids under "ALTAppGroups" in Info.plist, so the id is read at runtime, never hard-coded.
// This file is compiled into BOTH the app and the widget extension.
enum SharedContainer {
    static let defaultGroupID = "group.xyz.gufy.player"

    // The group id to use, given an Info.plist dictionary.
    // ALTAppGroups ["group.xyz.gufy.player.ABCDE12345"] -> "group.xyz.gufy.player.ABCDE12345"
    // Several: the first that starts with defaultGroupID, else the first one.
    // Missing, empty or not an array of strings -> defaultGroupID.
    static func groupID(info: [String: Any]?) -> String {
        guard let groups = info?["ALTAppGroups"] as? [String] else { return defaultGroupID }
        let usable = groups.filter { !$0.isEmpty }
        if let ours = usable.first(where: { $0.hasPrefix(defaultGroupID) }) { return ours }
        return usable.first ?? defaultGroupID
    }

    // The Info.plist to ask: this bundle's own, and (inside the widget extension, whose own
    // plist may lack the key) the app that contains it: MyApp.app/PlugIns/X.appex -> MyApp.app.
    private static func infoDictionaries() -> [[String: Any]] {
        var found: [[String: Any]] = []
        if let own = Bundle.main.infoDictionary { found.append(own) }
        if Bundle.main.bundleURL.pathExtension == "appex" {
            let host = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            if let hostInfo = NSDictionary(contentsOf: host.appendingPathComponent("Info.plist")) as? [String: Any] {
                found.append(hostInfo)
            }
        }
        return found
    }

    // The id this process should use: the first plist that has a non-empty ALTAppGroups wins.
    static var currentGroupID: String {
        for info in infoDictionaries() {
            if let groups = info["ALTAppGroups"] as? [String], groups.contains(where: { !$0.isEmpty }) {
                return groupID(info: info)
            }
        }
        return defaultGroupID
    }

    // The shared folder, or nil when the app was not signed with the group (simulator, CI).
    static var url: URL? {
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: currentGroupID)
    }

    // One log line written at launch, e.g. "app group: id=group.xyz.gufy.player.ABCDE12345 container=ok"
    // (container=none when `url` is nil). The id is not a secret, but nothing else is logged.
    static func launchLogLine() -> String {
        return "app group: id=\(currentGroupID) container=\(url == nil ? "none" : "ok")"
    }
}
