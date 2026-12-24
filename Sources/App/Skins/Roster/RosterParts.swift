import SwiftUI
import UIKit

// Shared parts of the Roster look: tokens, the stat rows (tracker counts as bars), the figure, the backdrop,
// the logo and the two button shapes.

enum RosterStyle {
    static let look = LookSkin.roster

    // colours (docs/design/round3/9-roster/style.css): a deep green-black ground, one accent taken from the era
    static let ground = Color(red: 0.027, green: 0.090, blue: 0.024)          // #071706
    static let accentFallback = Color(red: 0.788, green: 0.961, blue: 0.604)  // #c9f59a
    static let dim = Color.white.opacity(0.75)
    static let hair = Color.white.opacity(0.16)

    // sizes, on a 4/8 scale
    static let edge: CGFloat = 24

    /// Geist: all the words.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.skin(look, size: size, weight: weight)
    }

    /// Chakra Petch: numbers and stat labels, digits all the same width so columns line up.
    static func num(_ size: CGFloat) -> Font {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
        guard let ct = SkinFontMaker.make(family: "Chakra Petch", size: scaled, weight: .semibold) else {
            return .system(size: size, weight: .semibold).monospacedDigit()
        }
        return Font(ct).monospacedDigit()
    }

    /// The era's tint brought up to a clear light accent; the pale green of the mockup when unknown.
    static func accent(_ tint: RGBColor?) -> Color {
        guard let t = tint else { return accentFallback }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.6, max(0.3, Double(s))), brightness: 1.0)
    }

    /// The era tint darkened hard (the ground colour when unknown).
    static func dark(_ tint: RGBColor?, level: Double = 0.07) -> Color {
        guard let t = tint else { return ground }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.6, Double(s) * 0.7), brightness: level)
    }

    /// "1 song" / "N songs".
    static func songs(_ n: Int) -> String { n == 1 ? "1 song" : "\(n) songs" }
}

// MARK: stat rows

struct RosterStat: Identifiable, Equatable {
    var id: String
    var label: String
    var count: Int
}

enum RosterStats {
    /// The rows to draw: only the counts the tracker really has, in a fixed order. No facts or an empty tally: none.
    static func rows(_ facts: EraFacts?) -> [RosterStat] {
        guard let tally = facts?.tally, !tally.isEmpty else { return [] }
        var out: [RosterStat] = []
        if let n = tally.full { out.append(RosterStat(id: "full", label: "Full", count: n)) }
        if let n = tally.ogFiles { out.append(RosterStat(id: "og", label: "OG files", count: n)) }
        if let n = tally.snippets { out.append(RosterStat(id: "snippets", label: "Snippets", count: n)) }
        if let n = tally.unreleased { out.append(RosterStat(id: "unreleased", label: "Unreleased", count: n)) }
        return out
    }

    /// Bar length 0...1: this count over the largest shown count.
    static func fraction(_ count: Int, in rows: [RosterStat]) -> Double {
        let top = rows.map(\.count).max() ?? 0
        guard top > 0 else { return 0 }
        return min(1, max(0, Double(count) / Double(top)))
    }
}

/// The counts as bars. `stacked` puts the label and number above each bar (narrow columns); otherwise one line
/// per count: label, bar, number.
struct RosterStatBars: View {
    let rows: [RosterStat]
    var accent: Color = RosterStyle.accentFallback
    var stacked: Bool = false
    var rowHeight: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: stacked ? 12 : 0) {
            ForEach(rows) { row in
                let f = RosterStats.fraction(row.count, in: rows)
                Group {
                    if stacked {
                        VStack(spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(row.label).font(RosterStyle.num(12)).foregroundStyle(.white.opacity(0.85))
                                Spacer(minLength: 4)
                                Text("\(row.count)").font(RosterStyle.num(13)).foregroundStyle(.white)
                            }
                            bar(f)
                        }
                    } else {
                        HStack(spacing: 12) {
                            Text(row.label).font(RosterStyle.num(12)).foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(width: 84, alignment: .leading)
                            bar(f)
                            Text("\(row.count)").font(RosterStyle.num(13)).foregroundStyle(.white)
                                .frame(width: 36, alignment: .trailing)
                        }
                        .frame(height: rowHeight)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.label), \(row.count)")
            }
        }
    }

    private func bar(_ fraction: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(accent).frame(width: max(0, geo.size.width * CGFloat(fraction)))
            }
        }
        .frame(height: 5)
    }
}

// MARK: art

/// The era's figure (SkinArtView falls back to the moving or still cover, never blank), whole, aspect kept.
struct RosterFigure: View {
    let era: SkinEraArt
    var body: some View {
        SkinArtView(era: era, slot: .figure, contentMode: .fit)
    }
}

/// The ground behind a screen: pure black on the Saver look, else the era's scene (else its blurred cover)
/// under a dark veil in the era's colour.
struct RosterBackdrop: View {
    let era: SkinEraArt
    var veil: Double = 0.5
    /// Album and Home: the lower half goes calm and dark under the stat bars and the list.
    var darkBelow = false
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        if saverLook {
            Color.black
        } else {
            ZStack {
                RosterStyle.dark(era.tint)
                if era.source(.scene) == .scene {
                    Color.clear.overlay { SkinArtView(era: era, slot: .scene, contentMode: .fill) }.clipped()
                } else {
                    SkinBlurredCover(era: era, darken: 0.5)
                }
                RosterStyle.dark(era.tint).opacity(veil)
                if darkBelow {
                    let dark = RosterStyle.dark(era.tint)
                    LinearGradient(stops: [.init(color: dark.opacity(0), location: 0),
                                           .init(color: dark.opacity(0.88), location: 0.48),
                                           .init(color: dark.opacity(0.88), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
        }
    }
}

/// The era's name logo (its own name in text when it has none), kept whole inside the box and left-aligned.
struct RosterLogo: View {
    let era: SkinEraArt
    var width: CGFloat = 200
    var height: CGFloat = 64

    var body: some View {
        SkinArtView(era: era, slot: .logo, contentMode: .fit, skin: RosterStyle.look, titleSize: 30)
            .frame(maxWidth: width, maxHeight: height, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(era.albumTitle)
    }
}

// MARK: buttons

/// A pill button: filled with the accent (dark text) or outlined (white text). At least 48 pt tall.
struct RosterButton: View {
    let title: String
    var icon: String? = nil
    var filled: Bool = true
    var accent: Color = RosterStyle.accentFallback
    var id: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(RosterStyle.text(15, .semibold))
            .foregroundStyle(filled ? RosterStyle.ground : Color.white)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background { Capsule().fill(filled ? accent : Color.black.opacity(0.35)) }
            .overlay { Capsule().strokeBorder(accent, lineWidth: filled ? 0 : 1.5) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(SkinOptionalID(id: id))
    }
}

/// The round back button on the album page.
struct RosterBackButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.black.opacity(0.5)))
                .overlay(Circle().strokeBorder(RosterStyle.hair, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel("Back").accessibilityIdentifier("skinBack")
    }
}
