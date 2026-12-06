import Foundation

// Made-up listening history for the screenshot tests (-FakePlex), so the Stats page has
// something to show. Same result every time for the same day.
enum FakeHistory {
    static func records(tracks: [Track], now: Date, calendar: Calendar = .current) -> [PlayRecord] {
        guard !tracks.isEmpty else { return [] }
        var seed: UInt64 = 12345
        func next(_ limit: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(limit))
        }
        var result: [PlayRecord] = []
        let today = calendar.startOfDay(for: now)
        for back in stride(from: 70, through: 0, by: -1) {
            // Quiet days at 19 and 44 days ago break the streak; today starts light.
            if back == 19 || back == 44 || back == 45 || back == 46 { continue }
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            let plays = back == 0 ? 3 : 3 + next(9)
            for slot in 0..<plays {
                // Mostly evenings and a morning commute.
                let hours = [8, 8, 9, 12, 13, 17, 18, 19, 20, 20, 21, 21, 22, 23]
                let hour = hours[next(hours.count)]
                var stamp = day.addingTimeInterval(Double(hour * 3600 + next(3000)))
                // Today's plays are always in the recent past (every 5 minutes back from now), so "this week"
                // is never empty, even when the demo opens early in the morning on the first day of the week.
                if back == 0 { stamp = max(today, now.addingTimeInterval(-Double(300 * (slot + 1)))) }
                if stamp > now { continue }
                // Favour the first songs so the top lists have clear winners.
                let pick = next(100) < 55 ? next(min(8, tracks.count)) : next(tracks.count)
                let track = tracks[pick]
                let seconds = (track.durationMs ?? 180_000) / 1000
                result.append(PlayRecord(time: Int(stamp.timeIntervalSince1970), track: track.key,
                                         album: track.albumKey, artist: track.artist, seconds: seconds))
            }
        }
        // Older, lighter history (a bit over two years back) so Stats has more than one year to review.
        // It runs after the recent days, so those keep exactly the plays they always had.
        for back in stride(from: 760, through: 71, by: -1) {
            if next(3) == 0 { continue }          // about a third of the days are quiet
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            for _ in 0..<(1 + next(4)) {
                let hour = [8, 12, 18, 20, 21, 22][next(6)]
                let stamp = day.addingTimeInterval(Double(hour * 3600 + next(3000)))
                let track = tracks[next(100) < 50 ? next(min(8, tracks.count)) : next(tracks.count)]
                let seconds = (track.durationMs ?? 180_000) / 1000
                result.append(PlayRecord(time: Int(stamp.timeIntervalSince1970), track: track.key,
                                         album: track.albumKey, artist: track.artist, seconds: seconds))
            }
        }
        return result.sorted { $0.time < $1.time }
    }
}
