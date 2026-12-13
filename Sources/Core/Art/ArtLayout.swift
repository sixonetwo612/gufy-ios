import CoreGraphics

/// Placement maths for the owner's art, kept free of SwiftUI so it can be unit tested.
public enum ArtLayout {
    /// The biggest size with the given aspect (width / height) that fits inside `box`.
    /// Never larger than the box, never stretched. An empty box or bad aspect gives zero.
    public static func fit(aspect: Double, in box: CGSize) -> CGSize {
        guard aspect > 0, box.width > 0, box.height > 0 else { return .zero }
        var width = box.width
        var height = width / CGFloat(aspect)
        if height > box.height {
            height = box.height
            width = height * CGFloat(aspect)
        }
        return CGSize(width: width, height: height)
    }

    /// Left edge of the banner figure: art_right 0 = flush right, 1 = flush left.
    public static func figureX(bannerWidth: CGFloat, figureWidth: CGFloat, artRight: Double) -> CGFloat {
        let place = CGFloat(min(max(artRight, 0), 1))
        return (bannerWidth - figureWidth) * (1 - place)
    }

    /// The banner figure: drawn aspect-fit to the banner height (and never wider than the banner).
    public static func figureFrame(bannerSize: CGSize, figureAspect: Double, artRight: Double) -> CGRect {
        let size = fit(aspect: figureAspect, in: bannerSize)
        let x = figureX(bannerWidth: bannerSize.width, figureWidth: size.width, artRight: artRight)
        return CGRect(x: x, y: (bannerSize.height - size.height) / 2, width: size.width, height: size.height)
    }
}
