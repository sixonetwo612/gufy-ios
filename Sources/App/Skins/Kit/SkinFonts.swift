import SwiftUI
import UIKit
import CoreText

// The four look fonts are bundled as VARIABLE fonts (one file each, in Kit/Fonts, listed in UIAppFonts).
// The weight is not picked by a per-weight font name; it is set on the font's "wght" axis directly
// through CoreText. That works the same on every iOS 18 device, and it does not depend on how a
// variable font names its default instance (these four name it differently).

extension Font {
    /// The look's own font (LookSkin.fontFamily) at `size`, scaled with Dynamic Type relative to `style`.
    /// Falls back to the system font when the look has none or the font file is missing.
    static func skin(_ skin: LookSkin, size: CGFloat, weight: Font.Weight = .regular,
                     relativeTo style: Font.TextStyle = .body) -> Font {
        guard let family = skin.fontFamily else { return .system(size: size, weight: weight) }
        let scaled = SkinTextScale.scaled(size, style: style.skinUIStyle)
        guard let ct = SkinFontMaker.make(family: family, size: scaled, weight: weight) else {
            return .system(size: size, weight: weight)
        }
        return Font(ct)
    }
}

/// How the looks follow the iOS text size setting: up to the biggest ordinary size (XXXL). The five
/// accessibility sizes above it stay at XXXL, because a look's layout is mostly artwork at fixed places:
/// above XXXL its buttons left the screen and lines ran over each other (CI run 51669116855).
/// Classic follows every size.
enum SkinTextScale {
    /// The same limit for text that uses SwiftUI's own styles; the looks' hosts set it (SkinScreens.swift).
    static let limit: DynamicTypeSize = .xxxLarge

    static func scaled(_ size: CGFloat, style: UIFont.TextStyle = .body,
                       category: UIContentSizeCategory = UITraitCollection.current.preferredContentSizeCategory) -> CGFloat {
        let used: UIContentSizeCategory = category.isAccessibilityCategory ? .extraExtraExtraLarge : category
        return UIFontMetrics(forTextStyle: style)
            .scaledValue(for: size, compatibleWith: UITraitCollection(preferredContentSizeCategory: used))
    }
}

enum SkinFontMaker {
    /// A CoreText font for a bundled family at a size and weight, or nil when the file is not there.
    static func make(family: String, size: CGFloat, weight: Font.Weight) -> CTFont? {
        guard let base = baseFontName(family: family),
              let uiFont = UIFont(name: base, size: size) else { return nil }
        var axes: [Int: Double] = [axisWeight: weightValue(weight)]
        // Some families have more axes; keep them at normal width and a sensible optical size.
        if family == "Archivo" || family == "Bricolage Grotesque" { axes[axisWidth] = 100 }
        if family == "Bricolage Grotesque" { axes[axisOptical] = Double(min(96, max(12, size))) }
        let variation = axes.reduce(into: [NSNumber: NSNumber]()) { $0[NSNumber(value: $1.key)] = NSNumber(value: $1.value) }
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute as String: variation] as CFDictionary)
        return CTFontCreateCopyWithAttributes(uiFont as CTFont, size, nil, descriptor)
    }

    // Four-letter axis tags as numbers: 'wght', 'wdth', 'opsz'.
    private static let axisWeight = 0x77676874
    private static let axisWidth = 0x77647468
    private static let axisOptical = 0x6F70737A

    /// Weights the files cover: Regular (400) up to ExtraBold (800); lighter ones draw as Regular.
    static func weightValue(_ weight: Font.Weight) -> Double {
        if weight == .black || weight == .heavy { return 800 }
        if weight == .bold { return 700 }
        if weight == .semibold { return 600 }
        if weight == .medium { return 500 }
        return 400
    }

    /// Any name the system knows for the family (the first one found is used as the starting font).
    private static func baseFontName(family: String) -> String? {
        let known = UIFont.fontNames(forFamilyName: family)
        if let first = known.first { return first }
        for name in guesses(for: family) where UIFont(name: name, size: 12) != nil { return name }
        return nil
    }

    private static func guesses(for family: String) -> [String] {
        switch family {
        case "Schibsted Grotesk": return ["SchibstedGrotesk-Regular", "Schibsted Grotesk"]
        case "Geist": return ["Geist-Regular", "Geist"]
        case "Geist Mono": return ["GeistMono-Regular", "GeistMono", "Geist Mono"]
        case "Chakra Petch": return ["ChakraPetch-SemiBold", "Chakra Petch SemiBold", "Chakra Petch"]
        case "Archivo": return ["Archivo-SemiBold", "ArchivoRoman-Regular", "Archivo-Regular", "Archivo"]
        case "Bricolage Grotesque": return ["BricolageGrotesque-96ptExtraBold", "BricolageGrotesque-Regular", "Bricolage Grotesque"]
        default: return [family]
        }
    }
}

private extension Font.TextStyle {
    /// The matching UIKit text style, for Dynamic Type scaling.
    var skinUIStyle: UIFont.TextStyle {
        switch self {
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
