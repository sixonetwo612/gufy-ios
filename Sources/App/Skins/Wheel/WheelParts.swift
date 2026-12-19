import SwiftUI

// Shared pieces of the Wheel look: colours from the era's tint, the font, dark-glass panels, the pendant.

/// The font: Bricolage Grotesque at the look's few sizes (12 / 14 / 16 / 22 / 28).
func wheelFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .skin(WheelSkin.skin, size: size, weight: weight)
}

/// One accent (the era's tint, lifted so it reads on dark) and tinted near-black darks. Never pure black or white.
struct WheelPalette {
    let accent: Color
    let ink: Color
    let dim: Color
    let night: Color

    init(_ era: SkinEraArt) {
        // Fallback tint is AftërLyfe's #a9cfe8.
        let t = era.tint ?? RGBColor(r: 0.66, g: 0.81, b: 0.91)
        func lift(_ v: Double) -> Double { 0.35 + 0.65 * min(1, max(0, v)) }
        accent = Color(red: lift(t.r), green: lift(t.g), blue: lift(t.b))
        ink = Color(red: 0.90 + 0.07 * t.r, green: 0.90 + 0.07 * t.g, blue: 0.90 + 0.07 * t.b)
        dim = Color(red: 0.90 + 0.07 * t.r, green: 0.90 + 0.07 * t.g, blue: 0.90 + 0.07 * t.b).opacity(0.68)
        night = Color(red: 0.02 + 0.07 * t.r, green: 0.03 + 0.07 * t.g, blue: 0.04 + 0.07 * t.b)
    }
}

extension View {
    /// Dark tinted glass with a bright top edge (panels over art need the dark for text contrast).
    func wheelGlass(_ p: WheelPalette, corner: CGFloat) -> some View {
        modifier(WheelGlassSurface(palette: p, corner: corner))
    }
}

/// The wheelGlass look; a solid dark panel when still (Saver or Low Power Mode).
private struct WheelGlassSurface: ViewModifier {
    let palette: WheelPalette
    let corner: CGFloat
    @Environment(\.stillLook) private var still

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background {
                if still {
                    shape.fill(Velvet.Color.bar)
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(palette.night.opacity(0.42)))
                        .fxMarker(.blur)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.10), .white.opacity(0.25)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            }
    }
}

/// The era's pendant at `size`. With `fallback` false it draws nothing when the era has no pendant
/// (Now Playing and Album already show the cover); with true it shows the cover cropped round instead.
struct WheelPendant: View {
    let era: SkinEraArt
    let size: CGFloat
    var fallback: Bool = true

    var body: some View {
        if era.source(.pendant) == .pendant {
            SkinArtView(era: era, slot: .pendant, contentMode: .fit)
                .frame(width: size, height: size)
        } else if fallback {
            SkinArtView(era: era, slot: .pendant, contentMode: .fill, round: true)
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
        }
    }
}

/// A scene (or blurred cover) filling the screen, with a tinted dark veil. Never empty.
struct WheelBackground: View {
    let era: SkinEraArt
    let palette: WheelPalette
    /// Veil opacities at 0%, 32%, 56% and 78% of the height (Now Playing's curve; other screens pass their own).
    var veil: [Double] = [0.30, 0.0, 0.62, 0.9]
    var blur: CGFloat = 0
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        if saverLook {
            Color.black.ignoresSafeArea()
        } else {
            scene
        }
    }

    private var scene: some View {
        Color(palette.night)
            .overlay {
                if still {
                    // Still (Saver or Low Power Mode): never blurred. A screen that wants the art blurred
                    // (blur > 0) shows just the dark ground instead of the sharp art.
                    if blur <= 0 { SkinArtView(era: era, slot: .scene, contentMode: .fill) }
                } else {
                    SkinArtView(era: era, slot: .scene, contentMode: .fill).blur(radius: blur)
                        .fxMarker(.blur, active: blur > 0)
                }
            }
            .overlay {
                LinearGradient(stops: [
                    .init(color: palette.night.opacity(veil[0]), location: 0),
                    .init(color: palette.night.opacity(veil[1]), location: 0.32),
                    .init(color: palette.night.opacity(veil[2]), location: 0.56),
                    .init(color: palette.night.opacity(veil[3]), location: 0.78),
                ], startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .ignoresSafeArea()
    }
}

/// A 44 pt icon button.
struct WheelIconButton: View {
    let systemImage: String
    let label: String
    var id: String? = nil
    var tint: Color = .white
    var size: CGFloat = 22
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .modifier(SkinOptionalID(id: id))
    }
}
