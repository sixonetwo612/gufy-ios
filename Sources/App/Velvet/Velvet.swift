import SwiftUI

// The Velvet look: deep plum ground, soft glass cards, Manrope + Newsreader type,
// and covers that glow in their own colour. Colours and sizes follow the desktop player.
enum Velvet {
    // MARK: colours
    enum Color {
        static let groundTop = SwiftUI.Color(hex: 0x1A1420)
        static let groundFoot = SwiftUI.Color(hex: 0x0E0B12)
        static let bar = SwiftUI.Color(hex: 0x1E1A24)
        static let text = SwiftUI.Color(hex: 0xF4F1F8)
        static let muted = SwiftUI.Color(hex: 0xB2ACBD)
        static let faint = SwiftUI.Color(hex: 0x6F677D)
        static let primary = SwiftUI.Color(hex: 0xFF5266)
        static let ink = SwiftUI.Color(hex: 0x120F16)
        static let card = SwiftUI.Color.white.opacity(0.045)
        static let cardRaised = SwiftUI.Color.white.opacity(0.10)
        static let rule = SwiftUI.Color.white.opacity(0.07)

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

        // The glowing shadow under a cover: the colour 15% toward white.
        static func glowShadow(_ tint: RGBColor?) -> SwiftUI.Color {
            guard let tint = tint else { return .clear }
            return from(CoverColorMath.towardWhite(tint, amount: 0.15)).opacity(0.39)
        }
    }

    // MARK: type (all scale with Dynamic Type through relativeTo)
    enum Font {
        static func medium(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            .custom("Manrope-Medium", size: size, relativeTo: style)
        }
        static func semibold(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            .custom("Manrope-SemiBold", size: size, relativeTo: style)
        }
        static func bold(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            .custom("Manrope-Bold", size: size, relativeTo: style)
        }
        static func extraBold(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body) -> SwiftUI.Font {
            .custom("Manrope-ExtraBold", size: size, relativeTo: style)
        }
        // Serif titles.
        static func serif(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .title) -> SwiftUI.Font {
            .custom("Newsreader16pt-Medium", size: size, relativeTo: style)
        }

        static let body = medium(17, relativeTo: .body)
        static let pageTitle = serif(34, relativeTo: .largeTitle)
        static let albumTitle = serif(32, relativeTo: .title)
        static let nowPlayingTitle = serif(28, relativeTo: .title2)
        static let shelfTitle = serif(24, relativeTo: .title2)
        // Small caps-style labels: 11 bold, uppercase (call .uppercased() on the text).
        static let caps = bold(11, relativeTo: .caption2)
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

    var body: some View {
        ZStack {
            LinearGradient(colors: [Velvet.Color.groundTop, Velvet.Color.groundFoot],
                           startPoint: .top, endPoint: .bottom)
            if let tint = tint {
                let colour = Velvet.Color.from(tint)
                LinearGradient(stops: [
                    .init(color: colour.opacity(glow), location: 0),
                    .init(color: colour.opacity(0), location: reach)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: styles

extension View {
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
struct VelvetGlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Velvet.Color.rule, lineWidth: 1))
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
