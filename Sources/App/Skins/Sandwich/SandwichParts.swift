import SwiftUI

// Sandwich: small shared parts (colours, the figure layer, buttons) used by the three screens.

/// One dominant colour (the era's tint, darkened) and one accent (the same tint, lightened).
/// Never pure black or white; with no known tint it falls back to the green of the 2093 mockup.
struct SandwichPalette {
    let accent: Color
    let dark: Color

    init(_ era: SkinEraArt) {
        if let t = era.tint {
            accent = Color(CoverColorMath.readableAccent(t, fallback: RGBColor(r: 0.79, g: 0.96, b: 0.60)))
            dark = Color(red: t.r * 0.14 + 0.012, green: t.g * 0.14 + 0.012, blue: t.b * 0.14 + 0.012)
        } else {
            accent = Color(red: 0.79, green: 0.96, blue: 0.60)
            dark = Color(red: 0.03, green: 0.09, blue: 0.02)
        }
    }
}

extension Font {
    /// The Sandwich text face.
    static func sandwich(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .skin(.sandwich, size: size, weight: weight)
    }
}

/// The front layer. A real cut-out figure draws as it is; an era without one draws its cover as a
/// rounded card instead (never a square cover pretending to be a figure).
struct SandwichFigure: View {
    let era: SkinEraArt
    /// Side of the cover card used when the era has no figure.
    var cardSize: CGFloat = 96

    var body: some View {
        if era.source(.figure) == .figure {
            SkinArtView(era: era, slot: .figure, contentMode: .fit)
        } else {
            SkinArtView(era: era, slot: .cover, contentMode: .fill)
                .frame(width: cardSize, height: cardSize)
                .clipShape(RoundedRectangle(cornerRadius: cardSize * 0.16, style: .continuous))
                .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
        }
    }
}

/// A round 44 pt glass button with one symbol (close, back, search, settings).
struct SandwichIconButton: View {
    let systemImage: String
    let label: String
    var id: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .stillMaterial(in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .modifier(SkinOptionalID(id: id))
    }
}

/// The Play (tinted, pass `accent`) and Shuffle (glass) pills on the album page. 44 pt tall.
struct SandwichPill: View {
    let title: String
    let systemImage: String
    var accent: Color? = nil
    let id: String
    let action: () -> Void
    @Environment(\.stillLook) private var still
    @Environment(\.saverLook) private var saverLook

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage).font(.system(size: 14, weight: .semibold))
                Text(title).font(.sandwich(15, .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background { fill }
            .overlay(Capsule().strokeBorder((accent ?? Color.white).opacity(accent == nil ? 0.25 : 0.85),
                                            lineWidth: accent == nil ? 1 : 1.5))
            .shadow(color: saverLook ? .clear : (accent ?? Color.clear).opacity(0.4), radius: 10)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var fill: some View {
        if let accent {
            Capsule().fill(LinearGradient(colors: [accent.opacity(0.42), accent.opacity(0.16)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
        } else if still {
            Capsule().fill(Velvet.Color.bar)
        } else {
            Capsule().fill(.ultraThinMaterial).fxMarker(.blur)
        }
    }
}

/// "V2" in a small outlined badge.
struct SandwichVersionBadge: View {
    let text: String
    let accent: Color
    var body: some View {
        Text(text)
            .font(.sandwich(12, .semibold))
            .foregroundStyle(accent)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(accent, lineWidth: 1))
            .accessibilityLabel("version \(text)")
    }
}
