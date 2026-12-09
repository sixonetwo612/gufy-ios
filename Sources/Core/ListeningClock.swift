import Foundation

// Pure maths for the "Listening clock" card on the Stats screen.
enum ListeningClock {
    // Total plays for each of the 24 hours, summed over all weekday rows.
    // Short rows count as 0 for the missing hours.
    static func hourTotals(_ grid: [[Int]]) -> [Int] {
        var totals = [Int](repeating: 0, count: 24)
        for row in grid {
            for hour in 0..<min(24, row.count) {
                totals[hour] += row[hour]
            }
        }
        return totals
    }

    // The hour with the most plays; ties go to the earliest hour; nil when nothing was played.
    static func busiestHour(_ totals: [Int]) -> Int? {
        var best: Int?
        for (hour, plays) in totals.enumerated() where plays > 0 {
            if best == nil || plays > totals[best!] { best = hour }
        }
        return best
    }

    // Up to `count` hours with plays, most plays first, then earliest hour first.
    static func topHours(_ totals: [Int], count: Int) -> [Int] {
        let hours = totals.indices.filter { totals[$0] > 0 }
        let sorted = hours.sorted { totals[$0] != totals[$1] ? totals[$0] > totals[$1] : $0 < $1 }
        return Array(sorted.prefix(max(0, count)))
    }
}
