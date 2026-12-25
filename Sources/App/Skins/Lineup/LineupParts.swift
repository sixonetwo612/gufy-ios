import SwiftUI
import UIKit

// Shared parts of the Lineup look: every number from the mockup (docs/design/round3/7-lineup/style.css) lives
// in LineupStyle, and the logo is drawn through LineupLogo, which keeps each logo readable on the dark ground.

enum LineupStyle {
    static let look = LookSkin.lineup
    /// The ink colour (slightly warm white, never pure white).
    static let ink = Color(red: 0.957, green: 0.953, blue: 0.933)
    static let dim = ink.opacity(0.68)

    // sizes (the mockup uses 12, 14, 17, 20, 28)
    static let small: CGFloat = 12
    static let body: CGFloat = 14
    static let strong: CGFloat = 17
    static let list: CGFloat = 20
    static let title: CGFloat = 28
    // spacing
    static let margin: CGFloat = 16
    // Now Playing
    static let npLogoWidth: CGFloat = 361
    static let npLogoHeight: CGFloat = 211
    static let npGhostWidth: CGFloat = 900
    static let npGhostOpacity: Double = 0.045
    static let npGhostDrop: CGFloat = 236       // the faint copy sits this far below the logo, behind the controls
    static let npThumb: CGFloat = 64
    // Album
    static let alLogoWidth: CGFloat = 321
    static let alLogoHeight: CGFloat = 150
    static let alCover: CGFloat = 150
    static let alOverlap: CGFloat = 30
    static let alRow: CGFloat = 54
    // Home bill
    static let billInset: CGFloat = 20
    static let billGap: CGFloat = 16
    static let headSize = CGSize(width: 300, height: 86)   // clearly larger than a pair
    static let pairSize = CGSize(width: 165, height: 58)
    static let trioSize = CGSize(width: 105, height: 44)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.skin(look, size: size, weight: weight)
    }

    /// Hue and saturation of the era tint (a calm green when the tint is unknown).
    private static func hs(_ tint: RGBColor?) -> (h: Double, s: Double) {
        guard let t = tint else { return (0.3, 0.3) }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s))
    }

    /// The era tint darkened hard: the ground colour. `level` is the brightness, 0.05 ... 0.2.
    static func dark(_ tint: RGBColor?, level: Double) -> Color {
        let (h, s) = hs(tint)
        return Color(hue: h, saturation: min(0.5, s * 0.6), brightness: level)
    }

    /// The era's one sharp accent: its tint brought up to a bright, clear colour.
    static func accent(_ tint: RGBColor?) -> Color {
        let (h, s) = hs(tint)
        return Color(hue: h, saturation: min(0.65, max(0.35, s)), brightness: 1.0)
    }

    static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

/// An era's name logo (fit, never warped; the era name in Archivo when it has no logo). Behind it a soft light
/// patch (a plain gradient, no blur) lifts dark chrome logos off the dark ground; light logos are not harmed.
struct LineupLogo: View {
    let era: SkinEraArt
    var size: CGSize
    var titleSize: CGFloat = 20
    /// The soft patch behind the logo (off for the ghost and the big Now Playing logo).
    var backing: Bool = true

    var body: some View {
        SkinArtView(era: era, slot: .logo, skin: LineupStyle.look, titleSize: titleSize)
            .frame(width: size.width, height: size.height)
            .background {
                if backing {
                    LineupGlow(color: LineupStyle.accent(era.tint).opacity(0.22), size: CGSize(width: size.width * 1.1, height: size.height * 1.1))
                }
            }
    }
}

/// The ground of Now Playing and the album: the cover enlarged, blurred and darkened, with a veil going
/// darker toward the bottom. Plain black when the screen is still (Saver).
struct LineupBackdrop: View {
    let era: SkinEraArt
    var veilTop: Double = 0.35
    @Environment(\.saverLook) private var saverLook
    var body: some View {
        ZStack {
            if saverLook {
                Color.black
            } else {
                LineupStyle.dark(era.tint, level: 0.07)
                SkinBlurredCover(era: era, darken: 0.3)
                LinearGradient(colors: [LineupStyle.dark(era.tint, level: 0.07).opacity(veilTop),
                                        LineupStyle.dark(era.tint, level: 0.07).opacity(0.55),
                                        LineupStyle.dark(era.tint, level: 0.07).opacity(0.92)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}

/// A soft oval patch of colour that fades to nothing exactly at its edge (no hard box, no blur).
struct LineupGlow: View {
    let color: Color
    let size: CGSize
    var body: some View {
        RadialGradient(colors: [color, .clear], center: .center, startRadius: 0, endRadius: 50)
            .frame(width: 100, height: 100)
            .scaleEffect(x: size.width / 100, y: size.height / 100)
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
