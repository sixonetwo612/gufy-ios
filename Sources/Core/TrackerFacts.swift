import Foundation

// Tracker facts for the Time, Roster and X-ray looks (DESIGN.md "Batch 3 of the other looks").
// Pure values worked out from one tracker era (TrackerModels.swift): the trackers' saved copies, never the network.
// The app reaches them through the screen models' `tracker` closures (Sources/App/Skins/SkinModels.swift).
//
// Rules that must always hold:
// - Nothing is made up: a date that does not read cleanly is dropped (never guessed), a count the sheet does not give
//   stays nil, and the look then draws its fallback (DESIGN.md), never a blank, a zero or an invented number.
// - Versions of a song are the era's songs with the same TrackerMatch.plainWords (bracketed text dropped), ordered by
//   version number (unnumbered first), then sheet row.
// - Everything here is pure. Work it out once when a screen appears (or the song changes), never in `body`.

/// A day as a tracker writes it. The month and day may be unknown ("2024"); a day is only kept with a month.
struct FactDate: Hashable, Comparable {
    var year: Int
    var month: Int?
    var day: Int?

    /// "Feb 16, 2024", "Feb 2024" or "2024".
    var text: String {
        guard let month = month else { return String(year) }
        let name = FactDate.monthNames[month - 1]
        guard let day = day else { return "\(name) \(year)" }
        return "\(name) \(day), \(year)"
    }

    /// Unknown month or day sorts first: 2024 < Jan 2024 < Jan 1, 2024.
    static func < (a: FactDate, b: FactDate) -> Bool {
        (a.year, a.month ?? 0, a.day ?? 0) < (b.year, b.month ?? 0, b.day ?? 0)
    }

    static let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

/// The era's counts from the tracker's summary row (TrackerEra.counts). nil = the sheet does not say.
struct EraTally: Equatable {
    var full: Int?
    var ogFiles: Int?
    var snippets: Int?
    var unreleased: Int?

    var isEmpty: Bool { full == nil && ogFiles == nil && snippets == nil && unreleased == nil }
}

/// One dated line of the era's timeline: "Sep 8, 2023" + "Lyfestyle Corporation announced".
struct DatedEvent: Equatable {
    var date: FactDate
    var text: String
}

/// One song row of the tracker, as a look shows it.
struct TrackedSong: Equatable, Identifiable {
    /// TrackerSong.row (unique within the era).
    var id: Int
    /// TrackerSong.displayTitle: "Psycho CEO [V2]".
    var title: String
    /// TrackerMatch.plainWords(title): the versions of one song share it.
    var base: [String]
    /// TrackerFacts.versionNumber(title): 2 for "Psycho CEO [V2]", nil without a version mark.
    var version: Int?
    /// The Leak Date cell, read with TrackerFacts.date.
    var leaked: FactDate?
    /// The "File Date" cell, read with TrackerFacts.date.
    var recorded: FactDate?
    /// The Type cell: "OG File", "Throwaway", "Demo".
    var kind: String?
    /// The "Available Length" cell: "OG File", "Full", "Snippet", "Tagged".
    var available: String?
    /// The "Quality" cell: "CD Quality", "Lossless", "High Quality".
    var quality: String?
    /// The notes cell ("" when none).
    var notes: String
    /// false when the sheet says there is no audio of it (TrackerSong.isNotAvailable).
    var isAvailable: Bool

    /// "V2", or "" without a version mark.
    var versionLabel: String { version.map { "V\($0)" } ?? "" }
    /// Available length and quality joined: "OG File, CD Quality"; "" when neither is known.
    var detail: String { [available, quality].compactMap { $0 }.joined(separator: ", ") }
}

/// What a tracker era says, for the looks.
struct EraFacts: Equatable {
    /// TrackerEra.name.
    var name: String
    var tally: EraTally
    /// The dated lines of TrackerEra.timeline, oldest first (TrackerFacts.events).
    var events: [DatedEvent]
    /// The newest event that says the era came out (TrackerFacts.released), nil when none does.
    var released: FactDate?
    /// TrackerEra.story (use AlbumStory.firstSentence for one line).
    var story: String
    /// Every song row, in sheet order.
    var songs: [TrackedSong]

    /// The tracker row for a library song title. Same plainWords as the title; then the row with the title's version
    /// number; a title without a number takes the row without one; otherwise the highest version.
    /// nil when no row has those words (or the title has none).
    /// Examples with rows "Psycho CEO [V1]", "Psycho CEO [V2]", "Psycho CEO": "Psycho CEO [V2]" -> the V2 row;
    /// "Psycho CEO" -> the unnumbered row; "psycho ceo (V9)" -> the V2 row; "Other" -> nil.
    func song(matching libraryTitle: String) -> TrackedSong? {
        let key = TrackerMatch.plainWords(libraryTitle)
        guard !key.isEmpty else { return nil }
        let group = versions(ofBase: key)
        guard !group.isEmpty else { return nil }
        let number = TrackerFacts.versionNumber(libraryTitle)
        if let hit = group.first(where: { $0.version == number }) { return hit }
        return group.last
    }

    /// All rows that are versions of `song` (itself included), unnumbered first, then by version number, then row.
    func versions(of song: TrackedSong) -> [TrackedSong] {
        song.base.isEmpty ? [song] : versions(ofBase: song.base)
    }

    /// The rows with a leak date, newest first; the same date keeps sheet order.
    var leaks: [TrackedSong] {
        songs.enumerated()
            .filter { $0.element.leaked != nil }
            .sorted { a, b in
                let da = a.element.leaked!, db = b.element.leaked!
                return da != db ? db < da : a.offset < b.offset
            }
            .map(\.element)
    }

    private func versions(ofBase base: [String]) -> [TrackedSong] {
        songs.enumerated()
            .filter { $0.element.base == base }
            .sorted { a, b in
                let va = a.element.version ?? -1, vb = b.element.version ?? -1
                return va != vb ? va < vb : a.offset < b.offset
            }
            .map(\.element)
    }
}

/// A song that leaked on today's month and day in an earlier year (Time's Home header).
struct DayMemory: Equatable {
    var song: TrackedSong
    /// EraFacts.name of the era it belongs to.
    var era: String
    /// The year asked for minus the leak year, at least 1.
    var yearsAgo: Int
}

enum TrackerFacts {
    /// A whole cell as a date: its first line, trimmed, must be exactly one date (see `leadingDate`), else nil.
    /// Examples: "Feb 16, 2024" -> 2024-2-16; "February 16 2024" -> same; "Sept 9, 2024" -> 2024-9-9;
    /// "2/16/2024" -> 2024-2-16 (month first); "2/16/24" -> 2024-2-16; "2024-02-16" -> same; "Feb 2024" -> 2024-2;
    /// "2024" -> 2024; "~2023" -> 2023; "Feb 16, 2024\n(OG)" -> 2024-2-16; "Feb 30, 2024" -> nil; "Feb 29, 2023" -> nil;
    /// "Feb 29, 2024" -> 2024-2-29; "13/1/2024" -> nil; "N/A" -> nil; "" -> nil; "Feb 16, 2024 maybe" -> nil;
    /// "Recorded 2018" -> nil; "1899" -> nil.
    static func date(_ cell: String) -> FactDate? {
        let line = cell.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard let found = leadingDate(line.trimmingCharacters(in: .whitespaces)), found.rest.isEmpty else { return nil }
        return found.date
    }

    /// A date at the very start of `text` (an optional "~" first), and the text after it with leading spaces and
    /// one separator (":", "-", "–", "—", ",") trimmed. Forms, tried in this order:
    /// month-name day[st|nd|rd|th][,] year; m/d/yyyy or m/d/yy (yy = 2000 + yy); yyyy-m-d; month-name[,] year; yyyy.
    /// A month name is 3+ letters that start the full English name ("Sep", "Sept", "September"; any case, an
    /// optional "." after it). Years 1900...2100; the day must exist in that month (leap years count).
    /// Examples: "Sep 8, 2023 Lyfestyle Corporation announced" -> (2023-9-8, "Lyfestyle Corporation announced");
    /// "2024: 2093 released" -> (2024, "2093 released"); "Feb 16, 2024 - 2093 officially releases" ->
    /// (2024-2-16, "2093 officially releases"); "Recorded 2018" -> nil; "Decided 2020" -> nil.
    static func leadingDate(_ text: String) -> (date: FactDate, rest: String)? {
        var s = Substring(text)
        if s.hasPrefix("~") { s = s.dropFirst().drop(while: { $0 == " " }) }
        let input = String(s)
        for form in forms {
            guard let match = form.regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
                  let date = form.read(match, input) else { continue }
            let end = Range(match.range, in: input)!.upperBound
            var rest = input[end...].drop(while: { $0 == " " || $0 == "\t" })
            if let first = rest.first, [":", "-", "–", "—", ","].contains(first) {
                rest = rest.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
            }
            return (date, String(rest).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    /// The dated lines of a timeline, oldest first (the same date keeps the sheet's order). Each line is trimmed and
    /// loses a leading "-", "•" or "*" bullet; a line without a leading date, or with nothing after it, is skipped.
    /// Example: "Sep 8, 2023 Lyfestyle Corporation announced\nRecorded at home\n- Feb 16, 2024: 2093 released" ->
    /// [(2023-9-8, "Lyfestyle Corporation announced"), (2024-2-16, "2093 released")].
    static func events(_ timeline: String) -> [DatedEvent] {
        var found: [(Int, DatedEvent)] = []
        for (index, raw) in timeline.components(separatedBy: .newlines).enumerated() {
            var line = Substring(raw.trimmingCharacters(in: .whitespaces))
            if let first = line.first, ["-", "•", "*"].contains(first) { line = line.dropFirst().drop(while: { $0 == " " }) }
            guard let hit = leadingDate(String(line)), !hit.rest.isEmpty else { continue }
            found.append((index, DatedEvent(date: hit.date, text: hit.rest)))
        }
        return found.sorted { a, b in a.1.date != b.1.date ? a.1.date < b.1.date : a.0 < b.0 }.map(\.1)
    }

    /// The date of the newest event whose text says "releas..." (any case) not as part of "unreleas...".
    /// Examples: [(2023, "announced"), (2024-2-16, "2093 officially releases")] -> 2024-2-16;
    /// [(2024, "55 still unreleased")] -> nil; [] -> nil.
    static func released(_ events: [DatedEvent]) -> FactDate? {
        events.last { event in
            event.text.lowercased().replacingOccurrences(of: "unreleas", with: "").contains("releas")
        }?.date
    }

    /// The counts from TrackerEra.counts. Split on "," and new lines; each piece is a whole number then a label.
    /// By label (lowercased, first match wins, the first number found for a field is kept): contains "unreleased" ->
    /// unreleased; has the word "og" -> ogFiles; contains "snippet" -> snippets; contains "full" -> full.
    /// Examples: "50 Total Full, 43 OG Files, 13 Snippets, 55 Unreleased" -> (50, 43, 13, 55);
    /// "4 Total Full, 1 OG Files" -> (4, 1, nil, nil); "6 OG File(s)\n2 Full" -> (2, 6, nil, nil);
    /// "Stems: 3, Tagged 2" -> empty; "" -> empty.
    static func tally(_ counts: String) -> EraTally {
        var tally = EraTally()
        for piece in counts.components(separatedBy: CharacterSet(charactersIn: ",\n")) {
            let text = piece.trimmingCharacters(in: .whitespaces)
            let digits = text.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty, let number = Int(digits) else { continue }
            let label = text.dropFirst(digits.count).lowercased()
            let words = label.split { !$0.isLetter }
            if label.contains("unreleased") {
                if tally.unreleased == nil { tally.unreleased = number }
            } else if words.contains("og") {
                if tally.ogFiles == nil { tally.ogFiles = number }
            } else if label.contains("snippet") {
                if tally.snippets == nil { tally.snippets = number }
            } else if label.contains("full") {
                if tally.full == nil { tally.full = number }
            }
        }
        return tally
    }

    /// The version number in a title: the first "[V2]" or "(V2)" (any case, spaces allowed inside, 1 or 2 digits).
    /// Examples: "Psycho CEO [V2]" -> 2; "Song (v 10)" -> 10; "Song [V1] [V3]" -> 1; "Song" -> nil; "V2 Song" -> nil;
    /// "Song [Version 2]" -> nil.
    static func versionNumber(_ title: String) -> Int? {
        guard let match = versionRegex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
              let range = Range(match.range(at: 1), in: title) else { return nil }
        return Int(title[range])
    }

    /// One tracker row as a look shows it (see TrackedSong for where each field comes from).
    static func song(_ song: TrackerSong) -> TrackedSong {
        TrackedSong(id: song.row, title: song.displayTitle, base: TrackerMatch.plainWords(song.displayTitle),
                    version: versionNumber(song.displayTitle), leaked: song.leakDate.flatMap(date),
                    recorded: song.cell("File Date").flatMap(date), kind: song.kind,
                    available: song.cell("Available Length"), quality: song.cell("Quality"),
                    notes: song.notes, isAvailable: !song.isNotAvailable)
    }

    /// A whole era.
    static func era(_ era: TrackerEra) -> EraFacts {
        let dated = events(era.timeline)
        return EraFacts(name: era.name, tally: tally(era.counts), events: dated, released: released(dated),
                        story: era.story, songs: era.songs.map(song))
    }

    /// The song leaked on `month`/`day` in the earliest year before `year`, across `eras` (pass them in Home's
    /// order: a tie in year goes to the earlier era, then the earlier row). nil when none.
    /// Example: Dec 28, 2026 with "If We being real [V1]" leaked Dec 28, 2024 -> (that song, its era, 2).
    static func onThisDay(month: Int, day: Int, year: Int, eras: [EraFacts]) -> DayMemory? {
        var best: DayMemory?
        for era in eras {
            for song in era.songs {
                guard let leaked = song.leaked, leaked.month == month, leaked.day == day, leaked.year < year else { continue }
                if best == nil || leaked.year < best!.song.leaked!.year {
                    best = DayMemory(song: song, era: era.name, yearsAgo: year - leaked.year)
                }
            }
        }
        return best
    }

    // MARK: date forms

    private struct Form {
        let regex: NSRegularExpression
        let read: (NSTextCheckingResult, String) -> FactDate?
    }

    private static let fullMonths = ["january", "february", "march", "april", "may", "june", "july", "august",
                                     "september", "october", "november", "december"]

    /// 1...12 for a month name: 3+ letters that start the full name, or "sept"; any case.
    static func monthNumber(_ word: String) -> Int? {
        let w = word.lowercased()
        guard w.count >= 3 else { return nil }
        if w == "sept" { return 9 }
        return fullMonths.firstIndex { $0.hasPrefix(w) }.map { $0 + 1 }
    }

    /// The days in a month: 31/30, February 29 in leap years (divisible by 4, not by 100 unless by 400), else 28.
    static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    private static func make(year: Int, month: Int?, day: Int?) -> FactDate? {
        guard (1900...2100).contains(year) else { return nil }
        if let month = month {
            guard (1...12).contains(month) else { return nil }
            if let day = day { guard (1...daysIn(month: month, year: year)).contains(day) else { return nil } }
        }
        return FactDate(year: year, month: month, day: month == nil ? nil : day)
    }

    private static func group(_ m: NSTextCheckingResult, _ i: Int, _ s: String) -> String? {
        Range(m.range(at: i), in: s).map { String(s[$0]) }
    }

    private static let forms: [Form] = {
        func rx(_ pattern: String) -> NSRegularExpression {
            try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
        return [
            // Feb 16, 2024 / February 16th 2024
            Form(regex: rx(#"^([a-z]{3,9})\.?\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})(?![0-9])"#)) { m, s in
                guard let month = group(m, 1, s).flatMap(monthNumber), let day = group(m, 2, s).flatMap({ Int($0) }),
                      let year = group(m, 3, s).flatMap({ Int($0) }) else { return nil }
                return make(year: year, month: month, day: day)
            },
            // 2/16/2024, 2/16/24 (month first)
            Form(regex: rx(#"^(\d{1,2})/(\d{1,2})/(\d{4}|\d{2})(?![0-9])"#)) { m, s in
                guard let month = group(m, 1, s).flatMap({ Int($0) }), let day = group(m, 2, s).flatMap({ Int($0) }),
                      let raw = group(m, 3, s), var year = Int(raw) else { return nil }
                if raw.count == 2 { year += 2000 }
                return make(year: year, month: month, day: day)
            },
            // 2024-02-16
            Form(regex: rx(#"^(\d{4})-(\d{1,2})-(\d{1,2})(?![0-9])"#)) { m, s in
                guard let year = group(m, 1, s).flatMap({ Int($0) }), let month = group(m, 2, s).flatMap({ Int($0) }),
                      let day = group(m, 3, s).flatMap({ Int($0) }) else { return nil }
                return make(year: year, month: month, day: day)
            },
            // Feb 2024
            Form(regex: rx(#"^([a-z]{3,9})\.?,?\s+(\d{4})(?![0-9])"#)) { m, s in
                guard let month = group(m, 1, s).flatMap(monthNumber), let year = group(m, 2, s).flatMap({ Int($0) })
                else { return nil }
                return make(year: year, month: month, day: nil)
            },
            // 2024
            Form(regex: rx(#"^(\d{4})(?![0-9])"#)) { m, s in
                group(m, 1, s).flatMap { Int($0) }.flatMap { make(year: $0, month: nil, day: nil) }
            },
        ]
    }()

    private static let versionRegex = try! NSRegularExpression(pattern: #"[\[(]\s*v\s*(\d{1,2})\s*[\])]"#,
                                                               options: [.caseInsensitive])
}
