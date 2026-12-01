import Foundation

// The weekly recap: a short text and fun mix names, written by the on-device model.
struct WeeklyRecap: Codable, Equatable {
    var generatedAt: Int
    var text: String
    var mixNames: [String: String]     // mix id -> fun name
}

enum RecapSchedule {
    static let week = 7 * 86_400

    // A new recap is due when there is none, or the last one is a week old.
    static func isDue(generatedAt: Int?, now: Int) -> Bool {
        guard let generatedAt = generatedAt else { return true }
        return now - generatedAt >= week
    }
}

// Turns the stats into the plain text the model gets (it never sees anything else).
enum RecapPrompt {
    // The busiest hour of the day (0-23) from the 7x24 grid, nil when nothing was played.
    static func busiestHour(_ grid: [[Int]]) -> Int? {
        var perHour = [Int](repeating: 0, count: 24)
        for row in grid {
            for (hour, value) in row.enumerated() where hour < 24 { perHour[hour] += value }
        }
        guard let best = perHour.max(), best > 0 else { return nil }
        return perHour.firstIndex(of: best)
    }

    static func hourText(_ hour: Int) -> String {
        let suffix = hour < 12 ? "am" : "pm"
        let shown = hour % 12 == 0 ? 12 : hour % 12
        return "\(shown)\(suffix)"
    }

    // `artists` and `songs` are already named, most played first.
    static func summary(weekSeconds: Int, weekPlays: Int, streak: Int, busiestHour: Int?,
                        artists: [String], songs: [String]) -> String {
        var lines = ["This week: \(weekPlays) plays, \(weekSeconds / 60) minutes listened."]
        if !artists.isEmpty { lines.append("Top artists: " + artists.prefix(5).joined(separator: ", ") + ".") }
        if !songs.isEmpty { lines.append("Top songs: " + songs.prefix(5).joined(separator: ", ") + ".") }
        lines.append("Listening streak: \(streak) days.")
        if let hour = busiestHour { lines.append("Busiest hour: \(hourText(hour)).") }
        return lines.joined(separator: "\n")
    }

    // Tidy what the model wrote: trim, drop quote marks, cap the length.
    static func clean(_ text: String, limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\"", with: "")
        return trimmed.count <= limit ? trimmed : String(trimmed.prefix(limit))
    }
}

// Something that can write the recap (the Apple model, or a fixed one for screenshots).
protocol RecapWriter: Sendable {
    func write(summary: String, mixes: [Mix]) async throws -> (text: String, names: [String: String])
}
