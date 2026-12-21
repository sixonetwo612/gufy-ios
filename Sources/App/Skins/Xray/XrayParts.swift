import SwiftUI
import UIKit

// Shared parts of the X-ray look: tokens, the stack of version sheets, the version chips, the fact grid,
// the count bar, and the small helpers that turn tracker rows into what the screens draw.
// Nothing is made up: a fact the tracker does not give is simply not drawn.

enum XrayStyle {
    static let look = LookSkin.xray

    // colours (docs/design/round3/10-xray/style.css): a near-black ground, white ink, one accent taken from the era
    static let ground = Color(red: 0.024, green: 0.043, blue: 0.067)       // #060b11
    static let ink = Color.white
    static let dim = Color.white.opacity(0.76)
    static let faint = Color.white.opacity(0.62)
    static let hair = Color.white.opacity(0.16)
    static let accentFallback = Color(red: 0.663, green: 0.812, blue: 0.910) // #a9cfe8
    /// The text colour on top of an accent fill.
    static let onAccent = Color(red: 0.027, green: 0.075, blue: 0.110)

    static let edge: CGFloat = 24

    /// Geist: the look's text. Scales with Dynamic Type.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.skin(look, size: size, weight: weight, relativeTo: .body)
    }

    /// Geist Mono: file facts (quality, type, dates).
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
        guard let ct = SkinFontMaker.make(family: "Geist Mono", size: scaled, weight: weight) else {
            return .system(size: size, weight: weight, design: .monospaced)
        }
        return Font(ct)
    }

    /// The era's tint brought up to a clear accent; pale blue when the tint is unknown.
    static func accent(_ tint: RGBColor?) -> Color {
        guard let t = tint else { return accentFallback }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.5, max(0.3, Double(s))), brightness: 1.0)
    }

    /// The era tint darkened hard (the ground colour when unknown).
    static func dark(_ tint: RGBColor?, level: Double = 0.06) -> Color {
        guard let t = tint else { return ground }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.5, Double(s) * 0.6), brightness: level)
    }
}

// MARK: ground

/// The cover blurred and darkened behind everything; pure black on the Saver look.
struct XrayGround: View {
    let era: SkinEraArt
    var veil: Double = 0.55
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        if saverLook {
            Color.black
        } else {
            ZStack {
                XrayStyle.dark(era.tint, level: 0.05)
                SkinBlurredCover(era: era, darken: veil)
                LinearGradient(colors: [XrayStyle.ground.opacity(0.1), XrayStyle.ground.opacity(0.92)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

// MARK: tracker helpers

extension TrackedSong {
    /// "V2", or "Base" for a row without a version number.
    var xrayChip: String { version.map { "V\($0)" } ?? "Base" }

    /// "V2 · OG File, CD Quality".
    var xrayLabel: String {
        let parts = [versionLabel, detail].filter { !$0.isEmpty }
        return parts.isEmpty ? "Another version" : parts.joined(separator: " · ")
    }

    /// The row says the song is only a snippet or partial.
    var xrayIsPartial: Bool {
        let words = [available, kind, quality].compactMap { $0?.lowercased() }.joined(separator: " ")
        return words.contains("snippet") || words.contains("partial")
    }
}

/// What the tracker knows about the song that is playing: its row and all its versions.
struct XrayTrack: Equatable {
    var row: TrackedSong?
    var versions: [TrackedSong]

    static let none = XrayTrack(row: nil, versions: [])

    /// Looks the song up in the era's facts. A version mark in the song ("V2") is kept so the right row is found.
    static func find(_ facts: EraFacts?, in song: SkinSong?) -> XrayTrack {
        guard let facts, let song else { return .none }
        let title = song.version.map { "\(song.title) [\($0)]" } ?? song.title
        guard let row = facts.song(matching: title) else { return .none }
        return XrayTrack(row: row, versions: facts.versions(of: row))
    }

    /// The versions drawn behind the cover: the others, at most three, the ones next to this one first.
    var backs: [TrackedSong] {
        guard let row, versions.count >= 2 else { return [] }
        let at = versions.firstIndex { $0.id == row.id } ?? 0
        let others = versions.enumerated().filter { $0.element.id != row.id }
        // distance from the playing version; ties keep the sheet order
        func gap(_ offset: Int) -> Int { abs(offset - at) }
        let near = others.sorted { a, b in
            gap(a.offset) != gap(b.offset) ? gap(a.offset) < gap(b.offset) : a.offset < b.offset
        }
        return Array(near.prefix(3).map(\.element))
    }
}

/// One label/value cell of the fact grid.
struct XrayFact: Identifiable, Equatable {
    var key: String
    var value: String
    var id: String { key }

    /// Quality / Type / Available / Leaked, only the ones with a value. With no tracker row, only the file's quality.
    static func list(row: TrackedSong?, fileQuality: String?) -> [XrayFact] {
        func clean(_ text: String?) -> String? {
            guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        var out: [XrayFact] = []
        if let v = clean(row?.quality) ?? clean(fileQuality) { out.append(XrayFact(key: "Quality", value: v)) }
        if let v = clean(row?.kind) { out.append(XrayFact(key: "Type", value: v)) }
        if let v = clean(row?.available) { out.append(XrayFact(key: "Available", value: v)) }
        if let v = row?.leaked?.text { out.append(XrayFact(key: "Leaked", value: v)) }
        return out
    }
}

// MARK: hatching

/// Diagonal lines: marks a version nobody has.
struct XrayHatch: View {
    var color: Color = .white.opacity(0.16)
    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 6
            }
            context.stroke(path, with: .color(color), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

// MARK: the stack

/// The cover with the song's other versions stacked behind it like sheets of film. Each back sheet shows a
/// strip: "V2 · OG File, CD Quality". A version nobody has is hatched and struck through.
struct XrayStack: View {
    let era: SkinEraArt
    let backs: [TrackedSong]
    let side: CGFloat

    static let step: CGFloat = 26

    /// Height of the whole stack.
    static func height(side: CGFloat, backs: Int) -> CGFloat { side + step * CGFloat(backs) }

    var body: some View {
        let count = backs.count
        ZStack(alignment: .top) {
            // farthest sheet first, so the nearer ones lie on top of it
            ForEach(Array(backs.enumerated().reversed()), id: \.element.id) { pair in
                let depth = pair.offset + 1
                sheet(pair.element, depth: depth)
                    .padding(.top, Self.step * CGFloat(count - depth))
            }
            SkinArtView(era: era, slot: .cover, contentMode: .fit)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(XrayStyle.hair, lineWidth: 1))
                .padding(.top, Self.step * CGFloat(count))
        }
        .frame(width: side, height: Self.height(side: side, backs: count), alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(backs.isEmpty ? era.albumTitle
                            : "Other versions: " + backs.map { $0.xrayLabel + ($0.isAvailable ? "" : ", not available") }.joined(separator: "; "))
    }

    private func sheet(_ song: TrackedSong, depth: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let level = 0.20 - 0.03 * Double(depth)   // farther sheets are darker
        return ZStack(alignment: .topLeading) {
            shape.fill(Color(white: level, opacity: 1))
            if !song.isAvailable { XrayHatch().clipShape(shape) }
            shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
            Text(song.xrayLabel)
                .font(XrayStyle.mono(11, .medium))
                .strikethrough(!song.isAvailable)
                .foregroundStyle(song.isAvailable ? XrayStyle.ink : XrayStyle.faint)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: Self.step)
        }
        .frame(width: max(60, side - 14 * CGFloat(depth)), height: 48)
    }
}

// MARK: chips and facts

/// One chip per version of the song. The one playing is filled; a version nobody has is hatched and struck through.
/// Only the library version has audio, so the chips are labels, not buttons.
struct XrayChips: View {
    let versions: [TrackedSong]
    let current: Int?
    let accent: Color

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(versions) { song in
                    chip(song, on: song.id == current)
                }
            }
        }
    }

    private func chip(_ song: TrackedSong, on: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Text(song.xrayChip)
            .font(XrayStyle.text(song.version == nil ? 12 : 14, .semibold))
            .strikethrough(!song.isAvailable)
            .foregroundStyle(on ? XrayStyle.onAccent : (song.isAvailable ? XrayStyle.ink : XrayStyle.faint))
            .frame(minWidth: 44, minHeight: 44)
            .padding(.horizontal, 4)
            .background(shape.fill(on ? accent : Color.white.opacity(0.10)))
            .overlay {
                if !song.isAvailable {
                    XrayHatch(color: .white.opacity(0.10)).clipShape(shape)
                }
            }
            .overlay(shape.strokeBorder(on ? Color.clear : Color.white.opacity(0.28), lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(song.xrayLabel)\(song.isAvailable ? "" : ", not available")\(on ? ", playing" : "")")
    }
}

/// Quality / Type / Available / Leaked in two columns.
struct XrayFactGrid: View {
    let facts: [XrayFact]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .topLeading),
                            GridItem(.flexible(), spacing: 16, alignment: .topLeading)],
                  alignment: .leading, spacing: 8) {
            ForEach(facts) { fact in
                VStack(alignment: .leading, spacing: 1) {
                    Text(fact.key).font(XrayStyle.text(11, .medium)).foregroundStyle(XrayStyle.faint)
                    Text(fact.value).font(XrayStyle.mono(13, .medium)).foregroundStyle(XrayStyle.ink)
                        .lineLimit(2).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: count bar (album)

/// The era's counts as one segmented bar with the numbers under it. Only counts the sheet gives are drawn.
struct XrayCountBar: View {
    let tally: EraTally
    let accent: Color

    private struct Part: Identifiable {
        var id: String
        var label: String
        var value: Int
        var level: Int
    }

    private var parts: [Part] {
        var out: [Part] = []
        if let v = tally.full, v > 0 { out.append(Part(id: "full", label: "full", value: v, level: 0)) }
        if let v = tally.ogFiles, v > 0 { out.append(Part(id: "og", label: "OG file", value: v, level: 1)) }
        if let v = tally.snippets, v > 0 { out.append(Part(id: "snippet", label: "snippet", value: v, level: 2)) }
        if let v = tally.unreleased, v > 0 { out.append(Part(id: "unreleased", label: "unreleased", value: v, level: 3)) }
        return out
    }

    var body: some View {
        let shown = parts
        let total = max(1, shown.reduce(0) { $0 + $1.value })
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    let usable = geo.size.width - 3 * CGFloat(max(0, shown.count - 1))
                    HStack(spacing: 3) {
                        ForEach(shown) { part in
                            swatch(part).frame(width: max(8, usable * CGFloat(part.value) / CGFloat(total)))
                        }
                    }
                }
                .frame(height: 10)
                HStack(alignment: .top, spacing: 14) {
                    ForEach(shown) { part in
                        HStack(alignment: .top, spacing: 6) {
                            swatch(part).frame(width: 10, height: 10).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(part.value)").font(XrayStyle.text(17, .semibold)).monospacedDigit()
                                Text(part.label).font(XrayStyle.text(11)).foregroundStyle(XrayStyle.dim)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// full = solid, OG file = lighter, snippet = lighter still, unreleased = hollow.
    @ViewBuilder private func swatch(_ part: Part) -> some View {
        switch part.level {
        case 0: Capsule().fill(accent)
        case 1: Capsule().fill(accent.opacity(0.65))
        case 2: Capsule().fill(accent.opacity(0.35))
        default: Capsule().strokeBorder(accent, lineWidth: 1.5)
        }
    }
}

// MARK: status dot (album rows)

enum XrayStatus {
    case full, partial, absent

    /// full = the tracker row exists and the file is there; partial = a snippet or partial; none = no row.
    static func of(_ row: TrackedSong?) -> XrayStatus {
        guard let row else { return .absent }
        if row.xrayIsPartial { return .partial }
        return row.isAvailable ? .full : .absent
    }

    var words: String {
        switch self {
        case .full: return "Full file"
        case .partial: return "Snippet"
        case .absent: return "Not in the tracker"
        }
    }
}

struct XrayDot: View {
    let status: XrayStatus
    let color: Color

    var body: some View {
        ZStack {
            switch status {
            case .full:
                Circle().fill(color)
            case .partial:
                Circle().strokeBorder(color, lineWidth: 1.5)
                Circle().trim(from: 0.25, to: 0.75).fill(color)   // the left half
            case .absent:
                Circle().strokeBorder(color, lineWidth: 1.5)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

// MARK: home data

/// What Home draws from the trackers: the newest leaks grouped by day, and the eras with songs still missing.
struct XrayHomeData: Equatable {
    struct Item: Identifiable, Equatable {
        var id: String
        var song: TrackedSong
        var eraID: String
    }
    struct Group: Identifiable, Equatable {
        var date: FactDate
        var items: [Item]
        var id: String { date.text }
    }
    struct Missing: Identifiable, Equatable {
        var id: String
        var count: Int
    }

    var groups: [Group] = []
    var missing: [Missing] = []

    var isEmpty: Bool { groups.isEmpty && missing.isEmpty }

    static func make(eras: [HomeEra], facts: [String: EraFacts], rows: Int = 6, missingRows: Int = 3) -> XrayHomeData {
        var leaks: [(order: Int, song: TrackedSong, era: String)] = []
        for (order, era) in eras.enumerated() {
            for song in facts[era.id]?.leaks ?? [] { leaks.append((order, song, era.id)) }
        }
        leaks.sort { a, b in
            guard let da = a.song.leaked, let db = b.song.leaked else { return a.order < b.order }
            return da != db ? db < da : a.order < b.order
        }
        var data = XrayHomeData()
        for leak in leaks.prefix(rows) {
            guard let date = leak.song.leaked else { continue }
            let item = Item(id: "\(leak.era)-\(leak.song.id)", song: leak.song, eraID: leak.era)
            if let last = data.groups.last, last.date == date {
                data.groups[data.groups.count - 1].items.append(item)
            } else {
                data.groups.append(Group(date: date, items: [item]))
            }
        }
        let counted = eras.compactMap { era -> Missing? in
            guard let n = facts[era.id]?.tally.unreleased, n > 0 else { return nil }
            return Missing(id: era.id, count: n)
        }
        // most missing first; the sort keeps Home's order for ties
        data.missing = counted.enumerated()
            .sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            .prefix(missingRows).map(\.element)
        return data
    }
}
