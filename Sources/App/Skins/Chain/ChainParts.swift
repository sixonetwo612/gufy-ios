import SwiftUI

// Chain look: small shared parts (colours, the hanging pendant, the capsule button).

enum ChainStyle {
    /// The deep cold ground the look sits on (#070c12).
    static let ground = Color(red: 7 / 255, green: 12 / 255, blue: 18 / 255)
    /// The cold veil over the blurred cover.
    static let veil = Color(red: 8 / 255, green: 20 / 255, blue: 36 / 255)
    /// The default accent (#a9cfe8) when the era has no known tint.
    static let defaultAccent = Color(red: 0xa9 / 255, green: 0xcf / 255, blue: 0xe8 / 255)

    /// The accent: the era's tint lifted toward white so it reads on the dark ground.
    static func accent(_ era: SkinEraArt) -> Color {
        guard let t = era.tint else { return defaultAccent }
        let lift = 0.55
        func up(_ v: Double) -> Double { min(1, v * (1 - lift) + lift) }
        return Color(red: up(t.r), green: up(t.g), blue: up(t.b))
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .skin(.chain, size: size, weight: weight, relativeTo: style)
    }
}

/// The era's pendant, hung from the top. A pendant picture is drawn as it is; when the era has none and the
/// fallback is a plain cover, the cover hangs on a thin thread inside rounded corners so it still looks meant.
struct ChainPendantArt: View {
    let era: SkinEraArt
    let height: CGFloat

    var body: some View {
        let source = era.source(.pendant)
        let isCover = source == .movingCover || source == .stillCover
        Group {
            if isCover {
                VStack(spacing: 0) {
                    Rectangle().fill(.white.opacity(0.4)).frame(width: 1, height: height * 0.28)
                    SkinArtView(era: era, slot: .pendant, contentMode: .fill)
                        .frame(width: height * 0.56, height: height * 0.56)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .frame(maxWidth: .infinity, maxHeight: height, alignment: .top)
            } else {
                SkinArtView(era: era, slot: .pendant, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: height)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
        .accessibilityHidden(true)
    }
}

/// Rotates its content around the top edge: the look's signature swing. It swings to the song's BPM while
/// playing, and stays at a still tilt when paused, in Reduce Motion, and in thumbnails.
struct ChainSwing<Content: View>: View {
    let bpm: Double?
    let playing: Bool
    var tilt: Double = 3.5
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.skinThumbnail) private var thumbnail
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stillLook) private var still
    // true = resting tilt; false = the far side of the swing
    @State private var rest = true

    private var active: Bool {
        StillRule.mayAnimate(still: still, reduceMotion: reduceMotion, playing: playing,
                             sceneActive: scenePhase == .active, thumbnail: thumbnail)
    }
    private var angle: Double { (active && !rest) ? -tilt : tilt }

    /// One sweep from side to side lasts two beats, kept between 1.2 and 4 seconds.
    private var sweep: Double { min(4, max(1.2, 120 / max(1, bpm ?? 80))) }

    var body: some View {
        content()
            // The animation covers the rotation only, so a changing cover inside never gets the endless swing.
            .animation(active ? .easeInOut(duration: sweep).repeatForever(autoreverses: true) : .easeOut(duration: 0.25)) {
                $0.rotationEffect(.degrees(angle), anchor: .top)
            }
            .fxMarker(.motion, active: active)
            .onAppear { rest = !active }
            .onChange(of: active) { _, now in rest = !now }
    }
}

/// A capsule button as wide as its column: a tinted fill (Play) or thin glass (Shuffle).
struct ChainCapsuleButton: View {
    let title: String
    let systemImage: String
    var tint: Color? = nil
    let id: String
    let action: () -> Void
    @Environment(\.stillLook) private var still

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(ChainStyle.font(15, .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                if let tint {
                    Capsule().fill(tint.opacity(0.28))
                } else if still {
                    Capsule().fill(Velvet.Color.bar)
                } else {
                    Capsule().fill(.ultraThinMaterial).fxMarker(.blur)
                }
            }
            .overlay(Capsule().strokeBorder(tint?.opacity(0.75) ?? .white.opacity(0.22), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// A one-pixel line in the look's hairline colour.
struct ChainHairline: View {
    var opacity: Double = 0.14
    var body: some View { Rectangle().fill(.white.opacity(opacity)).frame(height: 1) }
}
