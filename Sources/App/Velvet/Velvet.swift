import SwiftUI
import UIKit

// The Velvet look: deep plum ground, soft glass cards, Manrope + Newsreader type,
// and covers that glow in their own colour. Colours and sizes follow the desktop player.
enum Velvet {
    // Flat mode (Settings > Looks): no gradients, glows or glass; plain colours only.
    static var isFlat: Bool { LookStore.shared.flat }

    // MARK: colours (from the theme picked in Settings > Looks; Velvet's are the original values)
    enum Color {
        private static var palette: LookPalette { LookStore.shared.palette }

        static var groundTop: SwiftUI.Color { SwiftUI.Color(hex: palette.groundTop) }
        static var groundFoot: SwiftUI.Color { SwiftUI.Color(hex: palette.groundFoot) }
        static var bar: SwiftUI.Color { SwiftUI.Color(hex: palette.bar) }
        static var text: SwiftUI.Color { SwiftUI.Color(hex: palette.text) }
        static var muted: SwiftUI.Color { SwiftUI.Color(hex: palette.muted) }
        static var faint: SwiftUI.Color { SwiftUI.Color(hex: palette.faint) }
        // The theme's accent, or the playing cover's accent when "Tint the app" is on (LookStore.appTint).
        static var primary: SwiftUI.Color {
            if let tint = LookStore.shared.appTint {
                return from(CoverColorMath.towardWhite(tint, amount: 0.25))
            }
            return SwiftUI.Color(hex: palette.primary)
        }
        static var ink: SwiftUI.Color { SwiftUI.Color(hex: palette.ink) }
        static var card: SwiftUI.Color { SwiftUI.Color.white.opacity(palette.card) }
        static var cardRaised: SwiftUI.Color { SwiftUI.Color.white.opacity(palette.cardRaised) }
        static var rule: SwiftUI.Color { SwiftUI.Color.white.opacity(palette.rule) }

        // How strongly the cover colour washes the top of the screen.
        static let glow = 0.35

        static func from(_ c: RGBColor) -> SwiftUI.Color {
            SwiftUI.Color(red: c.r, green: c.g, blue: c.b)
        }

        // The accent drawn from a cover: its main colour, lightened so text stays readable.
        static func accent(_ tint: RGBColor?) -> SwiftUI.Color {
            guard let tint = tint else { return primary }
            return from(CoverColorMath.towardWhite(tint, amount: 0.25))
        }

        // The glowing shadow under a cover: the colour 15% toward white. None in flat mode.
        static func glowShadow(_ tint: RGBColor?) -> SwiftUI.Color {
            guard let tint = tint, !Velvet.isFlat else { return .clear }
            return from(CoverColorMath.towardWhite(tint, amount: 0.15)).opacity(0.39)
        }
    }

    // MARK: type (from the font picked in Settings > Looks; all scale with Dynamic Type)
    enum Font {
        static func medium(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            make(.medium, size, style, LookStore.shared.font.text)
        }
        static func semibold(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            make(.semibold, size, style, LookStore.shared.font.text)
        }
        static func bold(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            make(.bold, size, style, LookStore.shared.font.text)
        }
        static func extraBold(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            make(.extraBold, size, style, LookStore.shared.font.text)
        }
        // Serif titles (Newsreader in the Velvet font; the title family of the picked font otherwise).
        static func serif(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .title) -> SwiftUI.Font {
            make(.medium, size, style, LookStore.shared.font.titles)
        }

        static var body: SwiftUI.Font { medium(17, relativeTo: .body) }
        static var pageTitle: SwiftUI.Font { serif(34, relativeTo: .largeTitle) }
        static var albumTitle: SwiftUI.Font { serif(32, relativeTo: .title) }
        static var nowPlayingTitle: SwiftUI.Font { serif(28, relativeTo: .title2) }
        static var shelfTitle: SwiftUI.Font { serif(24, relativeTo: .title2) }
        // Small caps-style labels: 11 bold, uppercase (call .uppercased() on the text).
        static var caps: SwiftUI.Font { bold(11, relativeTo: .caption2) }

        enum Weight {
            case medium, semibold, bold, extraBold

            var manrope: String {
                switch self {
                case .medium: return "Manrope-Medium"
                case .semibold: return "Manrope-SemiBold"
                case .bold: return "Manrope-Bold"
                case .extraBold: return "Manrope-ExtraBold"
                }
            }

            var system: SwiftUI.Font.Weight {
                switch self {
                case .medium: return .medium
                case .semibold: return .semibold
                case .bold: return .bold
                case .extraBold: return .heavy
                }
            }
        }

        // One font in a family. Bundled fonts scale through relativeTo. System fonts have no
        // relativeTo for a custom size, so the size is scaled by UIFontMetrics here, and reading
        // LookStore.textSizeRevision redraws the view when the system text size changes.
        static func make(_ weight: Weight, _ size: CGFloat, _ style: SwiftUI.Font.TextStyle,
                         _ family: LookFamily) -> SwiftUI.Font {
            switch family {
            case .manrope:
                return .custom(weight.manrope, size: size, relativeTo: style)
            case .newsreader:
                return .custom("Newsreader16pt-Medium", size: size, relativeTo: style)
            case .sf:
                return system(weight, size, style, .default)
            case .sfRounded:
                return system(weight, size, style, .rounded)
            case .newYork:
                return system(weight, size, style, .serif)
            }
        }

        private static func system(_ weight: Weight, _ size: CGFloat, _ style: SwiftUI.Font.TextStyle,
                                   _ design: SwiftUI.Font.Design) -> SwiftUI.Font {
            _ = LookStore.shared.textSizeRevision
            let scaled = UIFontMetrics(forTextStyle: uiStyle(style)).scaledValue(for: size)
            return .system(size: scaled, weight: weight.system, design: design)
        }

        private static func uiStyle(_ style: SwiftUI.Font.TextStyle) -> UIFont.TextStyle {
            switch style {
            case .largeTitle: return .largeTitle
            case .title: return .title1
            case .title2: return .title2
            case .title3: return .title3
            case .headline: return .headline
            case .subheadline: return .subheadline
            case .callout: return .callout
            case .footnote: return .footnote
            case .caption: return .caption1
            case .caption2: return .caption2
            default: return .body
            }
        }
    }

    // Sizes from the desktop spec.
    enum Shape {
        static let card: CGFloat = 14
        static let hero: CGFloat = 32
        static let cover: CGFloat = 16
    }
}

extension SwiftUI.Color {
    // 0xRRGGBB as a colour.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: background

// The plum gradient, with the cover colour washing the top and fading out by a third of the way down.
struct VelvetBackground: View {
    var tint: RGBColor?
    var glow = Velvet.Color.glow          // how strong the wash is at the top
    var reach: CGFloat = 1.0 / 3.0        // how far down it fades out (0...1 of the height)

    // With no tint of its own, a screen takes the playing cover's colour when "Tint the app" is on.
    // Flat mode: one plain ground colour, no wash.
    var body: some View {
        ZStack {
            if Velvet.isFlat {
                Velvet.Color.groundTop
            } else {
                LinearGradient(colors: [Velvet.Color.groundTop, Velvet.Color.groundFoot],
                               startPoint: .top, endPoint: .bottom)
                if let wash = tint ?? LookStore.shared.appTint {
                    let colour = Velvet.Color.from(wash)
                    LinearGradient(stops: [
                        .init(color: colour.opacity(glow), location: 0),
                        .init(color: colour.opacity(0), location: reach)
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: styles

extension View {
    // The explanation under a group in a list: small and quiet. Needed because the app-wide font
    // would otherwise make it as big as the rows.
    func footerText() -> some View {
        font(.footnote).foregroundColor(.secondary)
    }

    // A soft glass card: faint white fill and a hairline edge. No dark shadows.
    func velvetCard(radius: CGFloat = Velvet.Shape.card) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Velvet.Color.card)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(Velvet.Color.rule, lineWidth: 1)
                )
        )
    }

    // A list row as a soft card. `current` rings it in the accent colour.
    func velvetRow(current: Bool = false, accent: SwiftUI.Color = Velvet.Color.primary) -> some View {
        listRowBackground(
            RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                .fill(current ? SwiftUI.Color.white.opacity(0.075) : Velvet.Color.card)
                .overlay(
                    RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                        .stroke(current ? accent.opacity(0.35) : Velvet.Color.rule, lineWidth: 1)
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 28, bottom: 8, trailing: 28))
        .listRowSeparator(.hidden)
    }

    // The Velvet ground behind a screen, washed with the given cover colour.
    func velvetBackground(_ tint: RGBColor?, glow: Double = Velvet.Color.glow, reach: CGFloat = 1.0 / 3.0) -> some View {
        background { VelvetBackground(tint: tint, glow: glow, reach: reach) }
    }

    // The same for a List (hides the list's own background first).
    func velvetList(_ tint: RGBColor?) -> some View {
        scrollContentBackground(.hidden).velvetBackground(tint)
    }

    // Washes the screen in the colour of the song that is playing (plain plum when nothing plays).
    func velvetPlayerWash(isList: Bool = false) -> some View {
        modifier(PlayerWash(isList: isList))
    }
}

private struct PlayerWash: ViewModifier {
    @EnvironmentObject private var player: PlayerModel
    let isList: Bool

    func body(content: Content) -> some View {
        let track = player.currentTrack
        CoverTintReader(thumb: track?.thumb, title: track?.album ?? "") { tint in
            let wash = track == nil ? nil : tint
            if isList {
                content.velvetList(wash)
            } else {
                content.velvetBackground(wash)
            }
        }
    }
}

// MARK: Liquid Glass (iOS 26) with a material fallback

// A round glass button background. Real Liquid Glass on iOS 26, a soft material before that.
// Flat mode: a plain raised circle instead.
struct VelvetGlassCircle: ViewModifier {
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        if still {
            // Saver or Low Power Mode: a solid circle, no glass.
            content
                .background(Velvet.Color.bar, in: Circle())
                .overlay(Circle().stroke(Velvet.Color.rule, lineWidth: 1))
        } else if Velvet.isFlat {
            content
                .background(Velvet.Color.cardRaised, in: Circle())
                .overlay(Circle().stroke(Velvet.Color.rule, lineWidth: 1))
        } else {
            glass(content)
        }
    }

    @ViewBuilder private func glass(_ content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .circle).fxMarker(.blur)
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Velvet.Color.rule, lineWidth: 1))
                .fxMarker(.blur)
        }
    }
}

// Groups glass shapes so they blend together (iOS 26); a plain container before that.
struct VelvetGlassGroup<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 24, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
