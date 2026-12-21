import SwiftUI
import UIKit

// Shared parts of the Stencil look: tokens, the letters (the era's logo as a window), the picture behind them,
// the thin edge round the letters, and the check that tells a fat logo from a thin one.

enum StencilStyle {
    static let look = LookSkin.stencil

    // colours (docs/design/round3/12-stencil/style.css): a near-black ground with a blue tint, one sharp accent
    static let ground = Color(red: 0.020, green: 0.031, blue: 0.059)      // #05080f
    static let ink = Color(red: 0.918, green: 0.953, blue: 1.0)           // #eaf3ff
    static let dim = ink.opacity(0.66)
    static let hair = ink.opacity(0.16)
    static let accentFallback = Color(red: 0.490, green: 0.722, blue: 1.0) // #7db8ff

    // sizes, on a 4/8 scale
    static let edge: CGFloat = 20
    static let railWidth: CGFloat = 72
    /// A logo whose solid part is thinner than this share of its picture is "thin": no good as a stencil.
    static let fatLimit = 0.22

    /// Big Shoulders Display: tall poster letters for titles. Scales with Dynamic Type.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        Font.skin(look, size: size, weight: weight, relativeTo: .largeTitle)
    }

    /// Big Shoulders Display at an exact size (no Dynamic Type), for letters that must fill a box.
    static func poster(_ size: CGFloat) -> Font {
        guard let family = look.fontFamily, let ct = SkinFontMaker.make(family: family, size: size, weight: .heavy) else {
            return .system(size: size, weight: .heavy)
        }
        return Font(ct)
    }

    /// Archivo: small text.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
        guard let ct = SkinFontMaker.make(family: "Archivo", size: scaled, weight: weight) else {
            return .system(size: size, weight: weight)
        }
        return Font(ct)
    }

    /// The era's tint brought up to a clear accent; the sky blue of the mockup when the tint is unknown.
    static func accent(_ tint: RGBColor?) -> Color {
        guard let t = tint else { return accentFallback }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.6, max(0.35, Double(s))), brightness: 1.0)
    }

    /// The era tint darkened hard (the ground colour when unknown).
    static func dark(_ tint: RGBColor?, level: Double = 0.06) -> Color {
        guard let t = tint else { return ground }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: t.r, green: t.g, blue: t.b, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: min(0.5, Double(s) * 0.6), brightness: level)
    }

    /// The still logo of an era (else its moving logo's poster); nil when it has none.
    static func logoAsset(_ era: SkinEraArt) -> ArtAsset? {
        era.art?.logo?.still ?? era.art?.logo?.motion
    }
}

// MARK: fat or thin

enum StencilInk {
    /// The share (0...1) of a picture that is solid (alpha above half), measured on a 48 x 48 copy.
    static func coverage(of image: UIImage) -> Double {
        guard let cg = image.cgImage else { return 1 }
        let side = 48
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return 1 }
        var solid = 0
        for i in stride(from: 3, to: bytes.count, by: 4) where bytes[i] > 128 { solid += 1 }
        return Double(solid) / Double(side * side)
    }

    /// True when the logo is fat enough to be a window. A picture without see-through parts (jpg) never is.
    /// When the file cannot be read yet, the logo gets the benefit of the doubt.
    @MainActor static func isFat(_ asset: ArtAsset) async -> Bool {
        if asset.type == .jpg { return false }
        let source = SkinStillsOnlySource.shared
        guard let file = await source.posterFile(for: asset),
              let image = await ArtImageLoader.load(file, maxPixels: 64) else { return true }
        return coverage(of: image) >= StencilStyle.fatLimit
    }
}

/// Measures the era's logo once per logo and writes the answer to `fat` (nil until known).
private struct StencilLogoCheck: ViewModifier {
    let era: SkinEraArt
    @Binding var fat: Bool?

    func body(content: Content) -> some View {
        let asset = StencilStyle.logoAsset(era)
        content.task(id: asset) {
            guard let asset else { fat = nil; return }
            fat = await StencilInk.isFat(asset)
        }
    }
}

extension View {
    /// Fills `fat` with whether the era's logo works as a stencil (see StencilInk).
    func stencilChecksLogo(of era: SkinEraArt, fat: Binding<Bool?>) -> some View {
        modifier(StencilLogoCheck(era: era, fat: fat))
    }
}

// MARK: the letters

/// The era's name in heavy Big Shoulders Display capitals, as big as its box lets it be. The stand-in when an
/// era has no logo, or a thin one.
struct StencilWord: View {
    let title: String
    var body: some View {
        GeometryReader { box in
            Text(title.uppercased())
                .font(StencilStyle.poster(max(24, box.size.height * 1.2)))
                .lineLimit(1)
                .minimumScaleFactor(0.05)
                .foregroundStyle(.white)
                .frame(width: box.size.width, height: box.size.height)
        }
    }
}

/// The shape of the window: the era's logo (aspect kept, fits the frame), or the era's name as heavy text
/// when it has no logo, or `word` is true (the logo is too thin). Only the shape (alpha) matters, so use it as a mask.
/// It never shows a video: the poster only.
struct StencilLetters: View {
    let era: SkinEraArt
    var word: Bool = false

    var body: some View {
        if !word, let asset = StencilStyle.logoAsset(era) {
            ArtAssetView(asset: asset, source: SkinStillsOnlySource.shared, contentMode: .fit) {
                StencilWord(title: era.albumTitle)
            }
        } else {
            StencilWord(title: era.albumTitle)
        }
    }
}

// MARK: the picture behind the letters

/// Which picture shows through the letters.
enum StencilPictureKind {
    /// The scene when the era has one, else the cover.
    case scene
    case cover
}

/// The picture, filling its frame without growing past it (aspect kept, cropped). Never blurred, never blank.
struct StencilPicture: View {
    let era: SkinEraArt
    var kind: StencilPictureKind = .scene

    var body: some View {
        Color.clear
            .overlay {
                if kind == .scene && era.source(.scene) == .scene {
                    SkinArtView(era: era, slot: .scene, contentMode: .fill, skin: StencilStyle.look)
                } else {
                    SkinArtView(era: era, slot: .cover, contentMode: .fill, skin: StencilStyle.look)
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// A thin light edge round the letters and, except on the Saver look, a soft shadow under them.
struct StencilEdge: ViewModifier {
    @Environment(\.saverLook) private var saverLook

    func body(content: Content) -> some View {
        content
            .shadow(color: .white.opacity(0.9), radius: 0.7)
            .shadow(color: .black.opacity(saverLook ? 0 : 0.6), radius: 10, y: 5)
    }
}

/// One stencil: the era's picture seen through the era's logo. A thin logo is drawn as the era's name in heavy
/// letters (`thin: .word`) or as the plain logo (`thin: .plain`, as the mockup's Home does).
struct StencilWindow: View {
    enum Thin { case word, plain }

    let era: SkinEraArt
    var kind: StencilPictureKind = .scene
    var thin: Thin = .word
    @State private var fat: Bool?

    var body: some View {
        Group {
            if thin == .plain, fat == false, let asset = StencilStyle.logoAsset(era) {
                // a thin logo is shown as it is
                ArtAssetView(asset: asset, source: SkinStillsOnlySource.shared, contentMode: .fit) {
                    StencilWord(title: era.albumTitle)
                }
            } else {
                StencilPicture(era: era, kind: kind)
                    .mask { StencilLetters(era: era, word: fat == false) }
                    .modifier(StencilEdge())
            }
        }
        .stencilChecksLogo(of: era, fat: $fat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(era.albumTitle)
    }
}
