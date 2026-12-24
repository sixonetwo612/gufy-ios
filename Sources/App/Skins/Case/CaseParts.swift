import SwiftUI
import UIKit

// Small shared parts of the Case look: colours taken from the era tint, the font, the open case.

enum CaseStyle {
    static let look = LookSkin.jewelCase
    /// The ink colour of the look (slightly warm white, never pure white).
    static let ink = Color(red: 0.953, green: 0.961, blue: 0.933)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.skin(look, size: size, weight: weight)
    }

    /// Hue and saturation of the era tint (a calm green when the tint is unknown).
    private static func hs(_ tint: RGBColor?) -> (h: Double, s: Double) {
        guard let t = tint else { return (0.33, 0.3) }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s))
    }

    /// The era tint darkened hard (the colour of a spine). `level` is the brightness, 0.08 ... 0.25.
    static func dark(_ tint: RGBColor?, level: Double) -> Color {
        let (h, s) = hs(tint)
        return Color(hue: h, saturation: min(0.6, s * 0.65), brightness: level)
    }

    /// The era's accent: its tint, brought up to a bright, clear colour.
    static func accent(_ tint: RGBColor?) -> Color {
        let (h, s) = hs(tint)
        return Color(hue: h, saturation: min(0.8, max(0.45, s)), brightness: 1.0)
    }

    static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

/// A jewel case seen from the front: a 30 pt spine on the left holding the logo turned 90 degrees,
/// the cover to its right, and (optionally) booklet pages peeking out behind the cover in 14 pt steps.
struct CaseOpenCase: View {
    let era: SkinEraArt
    let side: CGFloat
    var pages: Int = 0
    static let spine: CGFloat = 30
    static let step: CGFloat = 14

    var body: some View {
        let spine = Self.spine
        ZStack(alignment: .topLeading) {
            // booklet pages behind the cover, furthest first
            ForEach(Array(stride(from: pages, to: 0, by: -1)), id: \.self) { k in
                Rectangle()
                    .fill(CaseStyle.dark(era.tint, level: 0.15 + 0.02 * Double(k)))
                    .frame(width: side, height: side - 12)
                    .overlay(Rectangle().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                    .offset(x: spine + Self.step * CGFloat(k), y: 6)
            }
            SkinArtView(era: era, slot: .cover, contentMode: .fill)
                .frame(width: side, height: side)
                .clipped()
                .overlay(Rectangle().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                .offset(x: spine)
            ZStack {
                CaseStyle.dark(era.tint, level: 0.13)
                // the logo is turned so it reads top to bottom; leading becomes the top end, 12 pt down
                SkinArtView(era: era, slot: .logo, skin: CaseStyle.look, titleSize: 16)
                    .frame(width: max(40, side - 24), height: 22, alignment: .leading)
                    .rotationEffect(.degrees(90))
            }
            .frame(width: spine, height: side)
            .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.14)).frame(width: 1) }
            .clipped()
        }
        .frame(width: spine + side + Self.step * CGFloat(pages), height: side, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// The era's cover, enlarged, blurred and darkened, with a tinted veil that goes dark toward the bottom.
struct CaseBackdrop: View {
    let era: SkinEraArt
    @Environment(\.saverLook) private var saverLook
    var body: some View {
        ZStack {
            if saverLook {
                Color.black
            } else {
                CaseStyle.dark(era.tint, level: 0.09)
                SkinBlurredCover(era: era, darken: 0.3)
                LinearGradient(colors: [CaseStyle.dark(era.tint, level: 0.09).opacity(0.25),
                                        CaseStyle.dark(era.tint, level: 0.09).opacity(0.92)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}
