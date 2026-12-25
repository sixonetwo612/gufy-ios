import SwiftUI
import UIKit

// Shared parts of the Time look: colours and fonts, the date facts worked out from the tracker,
// and the year rail (the signature: a vertical strip of years with the song as a lit dot on its date).

enum TimeStyle {
    static let look = LookSkin.time

    // Near-black green ground and one pale-green accent (docs/design/round3/8-time/style.css).
    static let groundFallback = Color(red: 0.027, green: 0.090, blue: 0.024)   // #071706
    static let accentFallback = Color(red: 0.788, green: 0.961, blue: 0.604)   // #c9f59a
    static let ink = Color.white
    static let dim = Color.white.opacity(0.7)
    static let hair = Color.white.opacity(0.22)

    static let edge: CGFloat = 20
    /// Left edge of the content on Now Playing, clear of the rail.
    static let railGutter: CGFloat = 52

    /// Geist for text.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.skin(look, size: size, weight: weight, relativeTo: .body)
    }

    /// Big Shoulders Display for year numerals and big numbers (the Stencil look's family).
    static func year(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        Font.skin(.stencil, size: size, weight: weight, relativeTo: .largeTitle)
    }

    private static func hsb(_ tint: RGBColor) -> (h: CGFloat, s: CGFloat, b: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: tint.r, green: tint.g, blue: tint.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }

    /// The era's tint brought up to a clear accent; pale green when the tint is unknown.
    static func accent(_ tint: RGBColor?) -> Color {
        guard let tint else { return accentFallback }
        let c = hsb(tint)
        return Color(hue: Double(c.h), saturation: min(0.6, max(0.35, Double(c.s))), brightness: 1.0)
    }

    /// The era's tint darkened hard.
    static func ground(_ tint: RGBColor?) -> Color {
        guard let tint else { return groundFallback }
        let c = hsb(tint)
        return Color(hue: Double(c.h), saturation: min(0.6, Double(c.s) * 0.8), brightness: 0.08)
    }
}

// MARK: what the tracker says about the playing song

/// The dates and sentences Now Playing shows. Worked out once when the song changes, never in `body`.
struct TimeInfo: Equatable {
    /// The song's date: its leak date, else the era's release date, else the album year. nil = no dot, no chip.
    var date: FactDate?
    /// Up to two short lines about the era (timeline events, else the story's first sentence).
    var lines: [String] = []
    /// The era's dated events, for the small marks on the rail.
    var marks: [FactDate] = []

    static func make(song: SkinSong?, facts: EraFacts?) -> TimeInfo {
        var info = TimeInfo()
        let row = song.flatMap { facts?.song(matching: $0.title) }
        if let leaked = row?.leaked {
            info.date = leaked
        } else if let released = facts?.released {
            info.date = released
        } else if let year = song?.year {
            info.date = FactDate(year: year, month: nil, day: nil)
        }
        let events = (facts?.events ?? []).sorted { $0.date < $1.date }
        info.marks = events.map(\.date)
        if events.count >= 1 {
            info.lines = events.prefix(2).map { TimeText.eventLine($0) }
        } else if let first = TimeText.sentences(facts?.story ?? "", max: 1).first {
            info.lines = [first]
        }
        return info
    }
}

enum TimeText {
    /// "Sep 8, 2021: Announced."
    static func eventLine(_ event: DatedEvent) -> String {
        var text = event.text.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix(".") { text.removeLast() }
        guard let first = text.first else { return event.date.text }
        return "\(event.date.text): \(first.uppercased())\(text.dropFirst())."
    }

    /// The first `max` sentences of a story, each ending in a full stop.
    static func sentences(_ story: String, max count: Int) -> [String] {
        let parts = story.components(separatedBy: ". ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let done = parts.map { s -> String in
            (s.hasSuffix(".") || s.hasSuffix("!") || s.hasSuffix("?")) ? s : s + "."
        }
        return Array(done.prefix(count))
    }

    /// "Song [V1]" style title.
    static func title(_ song: SkinSong) -> String {
        song.version.map { "\(song.title) [\($0)]" } ?? song.title
    }
}

// MARK: the rail

/// A vertical strip of years. Small marks are the era's dated events; the big lit dot is the song's date.
/// With no date at all there is nothing to draw (and nothing is made up).
struct TimeRail: View {
    let marks: [FactDate]
    let lit: FactDate?
    let accent: Color
    let ground: Color

    @Environment(\.stillLook) private var still

    var body: some View {
        let years = (marks + (lit.map { [$0] } ?? [])).map(\.year)
        if let lo = years.min(), let hi = years.max() {
            GeometryReader { geo in
                let h = geo.size.height
                let count = hi - lo + 1
                let unit = h / CGFloat(count)
                // keep the year labels from touching: show every `step`-th year when there are many
                let labels = max(2, Int(h / 56))
                let step = max(1, Int((Double(count) / Double(labels)).rounded(.up)))
                ZStack(alignment: .topLeading) {
                    Capsule().fill(ground.opacity(0.78))
                    Capsule().strokeBorder(TimeStyle.hair, lineWidth: 1)
                    ForEach(0..<count, id: \.self) { i in
                        if i % step == 0 {
                            Rectangle().fill(Color.white.opacity(0.4)).frame(height: 1)
                                .offset(y: unit * CGFloat(i))
                            Text(String(lo + i))
                                .font(TimeStyle.year(13, .semibold))
                                .foregroundStyle(Color.white)
                                .lineLimit(1).fixedSize()   // all four digits, never cut
                                .frame(maxWidth: .infinity)
                                .offset(y: unit * CGFloat(i) + 2)
                        }
                    }
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, d in
                        Circle().fill(Color.white.opacity(0.6)).frame(width: 4, height: 4)
                            .frame(maxWidth: .infinity)
                            .offset(y: y(d, lo: lo, unit: unit, h: h) - 2)
                    }
                    if let lit {
                        Circle().fill(accent).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(accent.opacity(0.35), lineWidth: 4).padding(-4))
                            .shadow(color: still ? .clear : accent.opacity(0.6), radius: 8)
                            .frame(maxWidth: .infinity)
                            .offset(y: y(lit, lo: lo, unit: unit, h: h) - 9)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(lit.map { "Song date \($0.text)" } ?? "Timeline")
        }
    }

    /// Where a date sits down the strip: its year, plus how far into the year (a year with no month sits mid-year).
    private func y(_ d: FactDate, lo: Int, unit: CGFloat, h: CGFloat) -> CGFloat {
        var into = 0.5
        if let m = d.month {
            into = Double(m - 1) / 12 + Double((d.day ?? 1) - 1) / 372
        }
        let raw = (CGFloat(d.year - lo) + CGFloat(into)) * unit
        return min(h - 10, max(10, raw))
    }
}

/// The small date chip ("Feb 16, 2024").
struct TimeChip: View {
    let text: String
    let accent: Color
    let ground: Color

    var body: some View {
        Text(text)
            .font(TimeStyle.text(12, .medium))
            .foregroundStyle(accent)
            .padding(.horizontal, 12).frame(minHeight: 26)
            .background(Capsule().fill(ground.opacity(0.85)))
            .overlay(Capsule().strokeBorder(accent.opacity(0.5), lineWidth: 1))
    }
}
