import Foundation

// Pure rules for downloads (no files, no network). Unit tested in Tests/DownloadPlanTests.swift.
enum DownloadPlan {
    // The songs still to fetch, in the order to fetch them: groups oldest first (by addedAt; ties keep array order),
    // each group's trackKeys in order. A key shared by two groups appears once (at its first place). Keys in `done`
    // are left out.
    // Example: groups A(added 1: ["1","2"]), B(added 2: ["2","3"]), done ["1"] → ["2","3"].
    static func missing(groups: [DownloadGroup], done: Set<String>) -> [String] {
        // Oldest group first; Swift's sort is not guaranteed stable, so break ties by array position.
        let ordered = groups.enumerated().sorted { a, b in
            if a.element.addedAt != b.element.addedAt { return a.element.addedAt < b.element.addedAt }
            return a.offset < b.offset
        }
        var seen = Set<String>()
        var result: [String] = []
        for (_, group) in ordered {
            for key in group.trackKeys where !done.contains(key) && !seen.contains(key) {
                seen.insert(key)
                result.append(key)
            }
        }
        return result
    }

    // Songs on disk that no group lists any more (to delete). Order: as in `songs`.
    // Example: groups A(["1"]), songs ["1","9"] → [song "9"].
    static func unused(groups: [DownloadGroup], songs: [DownloadedSong]) -> [DownloadedSong] {
        var listed = Set<String>()
        for group in groups { listed.formUnion(group.trackKeys) }
        return songs.filter { !listed.contains($0.trackKey) }
    }

    // How far a group is: done = its distinct trackKeys present in `songs`, total = its distinct trackKeys,
    // bytes = the sum of those songs' bytes.
    // Example: group ["1","2","2","3"], songs {"1": 100 bytes, "3": 50 bytes} → done 2, total 3, bytes 150.
    static func progress(of group: DownloadGroup, songs: [String: DownloadedSong]) -> DownloadProgress {
        let keys = Set(group.trackKeys)
        var done = 0
        var bytes: Int64 = 0
        for key in keys {
            if let song = songs[key] {
                done += 1
                bytes += song.bytes
            }
        }
        return DownloadProgress(done: done, total: keys.count, bytes: bytes)
    }

    // Why downloading must wait right now, or nil when it may run. Checked in this order:
    //  1. offlineMode on                                   → .offlineMode
    //  2. !network.isOnline                                → .noNetwork
    //  3. network.isConstrained (Low Data Mode)            → .lowDataMode   (even with mobile data allowed)
    //  4. (!network.onWiFi || network.isExpensive) && !useMobileData → .needsWiFi  (hotspot Wi-Fi counts as mobile)
    //  5. otherwise                                        → nil
    static func pause(network: NetworkState, useMobileData: Bool, offlineMode: Bool) -> DownloadPause? {
        if offlineMode { return .offlineMode }
        if !network.isOnline { return .noNetwork }
        if network.isConstrained { return .lowDataMode }
        if (!network.onWiFi || network.isExpensive) && !useMobileData { return .needsWiFi }
        return nil
    }

    // The text for a pause reason, shown on the Downloads screen.
    // .noNetwork "Waiting for a connection", .lowDataMode "Paused in Low Data Mode",
    // .needsWiFi "Waiting for Wi-Fi", .offlineMode "Paused while Offline mode is on".
    static func text(for pause: DownloadPause) -> String {
        switch pause {
        case .noNetwork: return "Waiting for a connection"
        case .lowDataMode: return "Paused in Low Data Mode"
        case .needsWiFi: return "Waiting for Wi-Fi"
        case .offlineMode: return "Paused while Offline mode is on"
        }
    }

    // "1.2 GB", "340 MB", "12 MB", "0 MB": decimal units (1 MB = 1,000,000 bytes); MB rounded to a whole number,
    // GB with one decimal from 1,000,000,000 bytes up.
    // Examples: 0 → "0 MB", 499_999 → "0 MB", 12_400_000 → "12 MB", 999_499_999 → "999 MB",
    // 1_000_000_000 → "1.0 GB", 1_250_000_000 → "1.3 GB" (rounds half up).
    static func sizeText(_ bytes: Int64) -> String {
        let value = max(bytes, 0)
        let megabytes = (value + 500_000) / 1_000_000          // whole MB, half up
        if megabytes < 1000 { return "\(megabytes) MB" }
        let tenths = (value + 50_000_000) / 100_000_000        // GB with one decimal, half up
        return "\(tenths / 10).\(tenths % 10) GB"
    }
}
