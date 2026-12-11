import Foundation

// Batch 9c: the server makes a new blend mix every UTC day. The phone keeps the first mix it sees in each ISO week
// (per blend), so "Blend with a friend" changes once a week. A new mix is taken early only when the joined members
// change (someone joins or leaves), because the old mix no longer fits the group.

/// The mix kept for one blend this week.
struct WeeklyBlendSnapshot: Codable, Equatable {
    var blendId: String
    var week: String        // WeeklyBlend.weekKey, e.g. "2026-W50"
    var mix: BlendMix
}

enum WeeklyBlend {
    /// ISO 8601 week of `date` in `calendar`'s time zone, as "YYYY-Www" (year of the week, two-digit week).
    /// 2026-12-10 -> "2026-W50"; 2021-01-03 -> "2020-W53"; 2024-12-30 -> "2025-W01".
    static func weekKey(_ date: Date, calendar: Calendar = Calendar(identifier: .iso8601)) -> String {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = calendar.timeZone
        let parts = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", parts.yearForWeekOfYear ?? 0, parts.weekOfYear ?? 0)
    }

    /// Lowercased usernames of the members who joined (invites still open do not count).
    static func joinedSet(_ members: [BlendMember]) -> Set<String> {
        Set(members.filter(\.joined).map { $0.username.lowercased() })
    }

    /// Keep `old` when it is for the same blend, from `week`, and has the same joined members as `fresh`;
    /// otherwise a new snapshot of `fresh` for `week`.
    static func choose(old: WeeklyBlendSnapshot?, fresh: BlendMix, week: String) -> WeeklyBlendSnapshot {
        if let old, old.blendId == fresh.id, old.week == week,
           joinedSet(old.mix.members) == joinedSet(fresh.members) {
            return old
        }
        return WeeklyBlendSnapshot(blendId: fresh.id, week: week, mix: fresh)
    }
}

/// The saved snapshots (UserDefaults, Batch9Keys.weeklyBlends, JSON [blendId: snapshot]). Main thread only.
final class WeeklyBlendStore {
    private let defaults: UserDefaults
    private let calendar: Calendar

    init(defaults: UserDefaults = .standard, calendar: Calendar = Calendar(identifier: .iso8601)) {
        self.defaults = defaults
        self.calendar = calendar
    }

    func all() -> [String: WeeklyBlendSnapshot] {
        guard let data = defaults.data(forKey: Batch9Keys.weeklyBlends),
              let list = try? JSONDecoder().decode([String: WeeklyBlendSnapshot].self, from: data) else { return [:] }
        return list
    }

    /// The mix to show this week for `fresh.id`: the kept one, or `fresh` (then saved as this week's).
    @discardableResult
    func weekly(_ fresh: BlendMix, now: Date = Date()) -> BlendMix {
        var list = all()
        let picked = WeeklyBlend.choose(old: list[fresh.id], fresh: fresh, week: WeeklyBlend.weekKey(now, calendar: calendar))
        if list[fresh.id] != picked {
            list[fresh.id] = picked
            save(list)
        }
        return picked.mix
    }

    /// Drops the snapshots of blends no longer listed (left or deleted).
    func keepOnly(_ ids: Set<String>) {
        let list = all()
        let kept = list.filter { ids.contains($0.key) }
        if kept.count != list.count { save(kept) }
    }

    private func save(_ list: [String: WeeklyBlendSnapshot]) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: Batch9Keys.weeklyBlends) }
    }
}
