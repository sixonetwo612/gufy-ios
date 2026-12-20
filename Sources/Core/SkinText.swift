import Foundation

// Small text rules every look shares (pinned by LookSkinTests).
enum SkinText {
    /// Splits a trailing version mark in square brackets off a song title, so a look can draw it as a badge.
    /// Only a final "[...]" of 1 to 12 characters counts; the rest is trimmed.
    /// Examples: "Psycho CEO [V2]" -> ("Psycho CEO", "V2"); "Face The Flamë [V2]" -> ("Face The Flamë", "V2");
    /// "Poppin" -> ("Poppin", nil); "[V2]" -> ("[V2]", nil) (never an empty title);
    /// "A [b] c" -> ("A [b] c", nil); "Song []" -> ("Song []", nil).
    static func splitVersion(_ title: String) -> (title: String, version: String?) {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard t.hasSuffix("]"), let open = t.lastIndex(of: "[") else { return (t, nil) }
        let mark = String(t[t.index(after: open)..<t.index(before: t.endIndex)])
        let rest = String(t[..<open]).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty, (1...12).contains(mark.count), !mark.contains("[") else { return (t, nil) }
        return (rest, mark)
    }

    /// Clock time for elapsed and length. Negative or not finite counts as 0; seconds are floored.
    /// Examples: 0 -> "0:00"; 72 -> "1:12"; 225.9 -> "3:45"; 3725 -> "1:02:05"; -3 -> "0:00".
    static func clock(_ seconds: Double) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// Time left, with a minus sign. Examples: (72, 225) -> "-2:33"; (300, 225) -> "-0:00"; (0, 0) -> "-0:00".
    static func remaining(elapsed: Double, duration: Double) -> String {
        "-" + clock(max(0, duration - max(0, elapsed)))
    }

    /// The album facts line. Songs: "1 song" / "N songs" with a thousands comma; then the length:
    /// under an hour "N min" (rounded to the nearest minute, at least 1 when there is any time),
    /// else "H hr" or "H hr M min". No length part when totalSeconds <= 0.
    /// Examples: (21, 3720) -> "21 songs, 1 hr 2 min"; (1, 170) -> "1 song, 3 min"; (22, 4200) -> "22 songs, 1 hr 10 min";
    /// (12, 3600) -> "12 songs, 1 hr"; (2144, 0) -> "2,144 songs"; (3, 20) -> "3 songs, 1 min".
    static func albumFacts(songs: Int, totalSeconds: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        let n = f.string(from: NSNumber(value: songs)) ?? "\(songs)"
        let head = songs == 1 ? "1 song" : "\(n) songs"
        guard totalSeconds.isFinite, totalSeconds > 0 else { return head }
        let minutes = max(1, Int((totalSeconds / 60).rounded()))
        if minutes < 60 { return "\(head), \(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(head), \(h) hr" : "\(head), \(h) hr \(m) min"
    }

    /// The album page's booklet row: what the booklet holds. nil (no row) when it would only show the one cover
    /// the page already shows.
    /// Examples: (7, true, true) -> "Booklet: 7 covers, the era story, credits"; (1, true, false) -> "Booklet: 1 cover, the era story";
    /// (4, false, true) -> "Booklet: 4 covers, credits"; (2, false, false) -> "Booklet: 2 covers";
    /// (1, false, false) -> nil; (0, false, false) -> nil; (0, true, false) -> "Booklet: the era story".
    static func bookletLine(covers: Int, story: Bool, credits: Bool) -> String? {
        guard covers > 1 || story || credits else { return nil }
        var parts: [String] = []
        if covers > 0 { parts.append(covers == 1 ? "1 cover" : "\(covers) covers") }
        if story { parts.append("the era story") }
        if credits { parts.append("credits") }
        return "Booklet: " + parts.joined(separator: ", ")
    }
}
