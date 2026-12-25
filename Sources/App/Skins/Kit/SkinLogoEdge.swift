import SwiftUI
import UIKit

extension Color {
    init(_ c: RGBColor) { self.init(red: c.r, green: c.g, blue: c.b) }
}

/// Remembers which name logos are dark, so each logo file is measured once.
@MainActor
enum SkinLogoInk {
    private static var answers: [String: Bool] = [:]

    static func known(_ asset: ArtAsset?) -> Bool? { asset.flatMap { answers[$0.sha256] } }

    /// Nil when the file cannot be read yet (not remembered, so it is tried again next time).
    static func measure(_ asset: ArtAsset) async -> Bool? {
        if let done = answers[asset.sha256] { return done }
        guard let file = await SkinStillsOnlySource.shared.posterFile(for: asset),
              let image = await ArtImageLoader.load(file, maxPixels: 96),
              let bytes = pixels(of: image) else { return nil }
        let dark = LogoInk.needsEdge(premultiplied: bytes)
        answers[asset.sha256] = dark
        return dark
    }

    /// A 48 x 48 copy of the picture as premultiplied R, G, B, A bytes.
    static func pixels(of image: UIImage) -> [UInt8]? {
        guard let cg = image.cgImage else { return nil }
        let side = 48
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? bytes : nil
    }
}

/// Gives a dark name logo a thin light edge so it stays readable on the looks' dark grounds. Light logos
/// are drawn as they are. Still (Saver, Low Power Mode): the thin edge only, no soft glow.
struct SkinLogoEdge: ViewModifier {
    let asset: ArtAsset?
    @State private var measured: [String: Bool] = [:]
    @Environment(\.stillLook) private var still

    private var dark: Bool {
        guard let asset = asset else { return false }
        return measured[asset.sha256] ?? SkinLogoInk.known(asset) ?? false
    }

    func body(content: Content) -> some View {
        // Always the same view chain (clear shadows when light), so a moving logo is not rebuilt.
        content
            .shadow(color: .white.opacity(dark ? 0.85 : 0), radius: dark ? 0.8 : 0)
            .shadow(color: .white.opacity(dark ? 0.6 : 0), radius: dark ? 0.8 : 0)
            .shadow(color: .white.opacity(dark && !still ? 0.35 : 0), radius: dark && !still ? 9 : 0)
            .task(id: asset) {
                guard let asset = asset, let isDark = await SkinLogoInk.measure(asset) else { return }
                measured[asset.sha256] = isDark
            }
    }
}
