import SwiftUI
import UIKit

// Shared parts of the Title card look: tokens (colours, type, sizes), the title card itself, credit helpers.

enum TitleCardStyle {
    static let look = LookSkin.titleCard

    // colours (docs/design/round3/5-titlecard/style.css)
    static let ground = Color(red: 0.071, green: 0.035, blue: 0.027)       // #120907, warm near-black
    static let ink = Color(red: 0.969, green: 0.929, blue: 0.906)          // #f7ede7
    static let dim = ink.opacity(0.64)
    static let hair = ink.opacity(0.16)
    static let accentFallback = Color(red: 1.0, green: 0.478, blue: 0.322) // #ff7a52

    // sizes, on a 4/8 scale
    static let edge: CGFloat = 20            // page margin
    static let cardHeightHome: CGFloat = 200
    static let stripHeight: CGFloat = 40
    static let cardHeightAlbum: CGFloat = 292
    static let stillSize = CGSize(width: 64, height: 36)
    static let rowHeight: CGFloat = 52
    static let panelCorner: CGFloat = 30

    /// Sofia Sans Extra Condensed: the billing block, timecodes, the one place for capitals.
    static func cond(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        Font.skin(look, size: size, weight: weight)
    }

    /// Geist: everything else.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
        guard let ct = SkinFontMaker.make(family: "Geist", size: scaled, weight: weight) else {
            return .system(size: size, weight: weight)
        }
        return Font(ct)
    }

    /// The era's tint brought up to a clear accent; the film orange when the tint is unknown.
    static func accent(_ tint: RGBColor?) -> Color {
        guard let t = tint else { return accentFallback }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.75, max(0.45, Double(s))), brightness: 1.0)
    }

    /// The era tint darkened hard, for the strip under a card (the ground colour when unknown).
    static func dark(_ tint: RGBColor?, level: Double = 0.08) -> Color {
        guard let t = tint else { return ground }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.55, Double(s) * 0.6), brightness: level)
    }

    /// Film timecode: "00:58", "12:17" (hours roll into minutes).
    static func timecode(_ seconds: Double) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// The era scene, filling its frame without ever growing past it (aspect kept, cropped).
struct TitleCardScene: View {
    let era: SkinEraArt
    var body: some View {
        Color.clear.overlay { SkinArtView(era: era, slot: .scene, contentMode: .fill, skin: TitleCardStyle.look) }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// The title card: scene, a veil at the foot, a soft dark patch behind the logo, the logo centred, hairline edges.
/// `logoY` is where the logo's centre sits (0 top ... 1 bottom).
struct TitleCardFrame: View {
    let era: SkinEraArt
    var logoWidth: CGFloat = 250
    var logoY: CGFloat = 0.5
    var footVeil: CGFloat = 0.46

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                TitleCardScene(era: era)
                // veil at the foot so the strip or text under it reads
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(colors: [TitleCardStyle.ground.opacity(0), TitleCardStyle.ground.opacity(0.82)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: geo.size.height * footVeil)
                }
                // soft dark patch behind the logo (contrast for the title)
                RadialGradient(colors: [TitleCardStyle.ground.opacity(0.58), .clear], center: UnitPoint(x: 0.5, y: logoY),
                               startRadius: 0, endRadius: max(geo.size.width * 0.5, 80))
                SkinArtView(era: era, slot: .logo, skin: TitleCardStyle.look, titleSize: 44)
                    .frame(width: logoWidth, height: geo.size.height * 0.5)
                    .shadow(color: TitleCardStyle.ground.opacity(0.8), radius: 12)
                    .position(x: geo.size.width / 2, y: geo.size.height * logoY)
                    .accessibilityLabel(era.albumTitle)
            }
            .clipped()
            .overlay(alignment: .bottom) { Rectangle().fill(TitleCardStyle.hair).frame(height: 1) }
        }
    }
}

/// Producer names from the songs' credit lines ("prod. A, B & C"), the most frequent first.
enum TitleCardCredits {
    /// The names in one credit line; empty when the line is not a "prod." line.
    static func names(in credit: String) -> [String] {
        let lower = credit.lowercased()
        guard lower.hasPrefix("prod.") else { return [] }
        let rest = String(credit.dropFirst(5))
        return rest.replacingOccurrences(of: " & ", with: ",")
            .replacingOccurrences(of: " and ", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "…" && $0 != "..." }
    }

    /// The most frequent names across songs, ties in order of first appearance.
    static func top(_ songs: [SkinSong], limit: Int) -> [String] {
        var count: [String: Int] = [:]
        var order: [String] = []
        for song in songs {
            for name in names(in: song.credit) {
                if count[name] == nil { order.append(name) }
                count[name, default: 0] += 1
            }
        }
        let ranked = order.enumerated().sorted {
            let a = count[$0.element] ?? 0, b = count[$1.element] ?? 0
            return a != b ? a > b : $0.offset < $1.offset
        }
        return ranked.prefix(limit).map { $0.element }
    }
}
