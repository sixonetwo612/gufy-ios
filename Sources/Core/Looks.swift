import Foundation

// Phase 12 batch 3, "Looks": the plain rules behind the theme picker, the cover-coloured app,
// font choices, flat mode, app icons, lyric text and sideways Now Playing.
// Pure values only (no screens, easy to test). The app reads them through LookStore
// (Sources/App/Looks/LookStore.swift), and every Velvet colour and font follows it.

// The UserDefaults keys. A launch argument such as `-look.theme midnight` sets one for a UI test.
enum LookKeys {
    static let theme = "look.theme"            // LookTheme raw value, default "velvet"
    static let font = "look.font"              // LookFont raw value, default "velvet"
    static let flat = "look.flat"              // Bool, default false
    static let coverTint = "look.coverTint"    // Bool, default false: the whole app takes the playing cover's colour
    static let lyricsSize = "lyrics.size"      // LyricsTextSize raw value, default "standard"
    static let lyricsFont = "lyrics.font"      // LyricsTextFont raw value, default "serif"
    static let lyricsAlign = "lyrics.align"    // LyricsTextAlign raw value, default "leading"
    static let sideways = "np.sideways"        // Bool, default true: Now Playing turns with the phone
    static let skin = "look.skin"              // LookSkin raw value, default "classic" (today's screens)
    static let skinFollowsEra = "look.skinFollowsEra" // Bool, default false: "Look follows the era"
    static let skinByEra = "look.skinByEra"    // [String: String] (SkinChoice.eraKey -> LookSkin raw value), default empty
}

// The colours of one theme, as 0xRRGGBB. Every theme is dark (the app is dark only).
// `card`, `cardRaised` and `rule` are white laid over the ground, given as an opacity.
struct LookPalette: Equatable {
    var groundTop: UInt32
    var groundFoot: UInt32
    var bar: UInt32
    var text: UInt32
    var muted: UInt32
    var faint: UInt32
    var primary: UInt32
    var ink: UInt32
    var card: Double
    var cardRaised: Double
    var rule: Double
}

// Settings > Looks > Theme.
enum LookTheme: String, CaseIterable, Identifiable {
    case velvet     // deep plum, coral accent: the original look (default)
    case midnight   // deep navy, sky-blue accent
    case black      // pure black for OLED screens, coral accent
    case forest     // deep green, mint accent
    case ember      // warm brown, orange accent
    case slate      // neutral grey, gold accent

    var id: String { rawValue }

    // Anything unknown or missing is Velvet.
    static func resolve(_ raw: String?) -> LookTheme {
        guard let raw = raw, let theme = LookTheme(rawValue: raw) else { return .velvet }
        return theme
    }

    var title: String {
        switch self {
        case .velvet: return "Velvet"
        case .midnight: return "Midnight"
        case .black: return "Black"
        case .forest: return "Forest"
        case .ember: return "Ember"
        case .slate: return "Slate"
        }
    }

    // Velvet's values are exactly the original Velvet.Color values (pinned by LooksTests).
    var palette: LookPalette {
        switch self {
        case .velvet:
            return LookPalette(groundTop: 0x1A1420, groundFoot: 0x0E0B12, bar: 0x1E1A24, text: 0xF4F1F8,
                               muted: 0xB2ACBD, faint: 0x6F677D, primary: 0xFF5266, ink: 0x120F16,
                               card: 0.045, cardRaised: 0.10, rule: 0.07)
        case .midnight:
            return LookPalette(groundTop: 0x121A2B, groundFoot: 0x090D17, bar: 0x161E2E, text: 0xF1F4FA,
                               muted: 0xA9B3C6, faint: 0x66718A, primary: 0x5AA9FF, ink: 0x0B0F19,
                               card: 0.045, cardRaised: 0.10, rule: 0.07)
        case .black:
            return LookPalette(groundTop: 0x000000, groundFoot: 0x000000, bar: 0x0B0B0D, text: 0xF5F5F7,
                               muted: 0xADADB5, faint: 0x66666E, primary: 0xFF5266, ink: 0x000000,
                               card: 0.06, cardRaised: 0.12, rule: 0.09)
        case .forest:
            return LookPalette(groundTop: 0x13201A, groundFoot: 0x0A120E, bar: 0x18241E, text: 0xF0F6F2,
                               muted: 0xA8BCB0, faint: 0x63786B, primary: 0x4FD39A, ink: 0x0C1410,
                               card: 0.045, cardRaised: 0.10, rule: 0.07)
        case .ember:
            return LookPalette(groundTop: 0x22150F, groundFoot: 0x120B08, bar: 0x261A14, text: 0xF8F1EC,
                               muted: 0xC2AFA4, faint: 0x7D6A5F, primary: 0xFF8A3D, ink: 0x150D09,
                               card: 0.045, cardRaised: 0.10, rule: 0.07)
        case .slate:
            return LookPalette(groundTop: 0x1B1C1F, groundFoot: 0x0F1012, bar: 0x202125, text: 0xF2F3F5,
                               muted: 0xACAFB6, faint: 0x6B6E76, primary: 0xF2C14E, ink: 0x0F1012,
                               card: 0.045, cardRaised: 0.10, rule: 0.07)
        }
    }
}

// The type families a font choice is made of.
enum LookFamily: Equatable {
    case manrope      // bundled, four weights
    case newsreader   // bundled serif, one weight (titles)
    case sf           // the system font
    case sfRounded    // the system font, rounded design
    case newYork      // the system serif
}

// Settings > Looks > Font: one family for text, one for titles.
enum LookFont: String, CaseIterable, Identifiable {
    case velvet    // Manrope text, Newsreader titles (default)
    case system    // San Francisco everywhere
    case rounded   // San Francisco Rounded everywhere
    case classic   // San Francisco text, New York serif titles

    var id: String { rawValue }

    static func resolve(_ raw: String?) -> LookFont {
        guard let raw = raw, let font = LookFont(rawValue: raw) else { return .velvet }
        return font
    }

    var title: String {
        switch self {
        case .velvet: return "Velvet"
        case .system: return "System"
        case .rounded: return "Rounded"
        case .classic: return "Classic"
        }
    }

    var text: LookFamily {
        switch self {
        case .velvet: return .manrope
        case .system, .classic: return .sf
        case .rounded: return .sfRounded
        }
    }

    var titles: LookFamily {
        switch self {
        case .velvet: return .newsreader
        case .system: return .sf
        case .rounded: return .sfRounded
        case .classic: return .newYork
        }
    }
}

// "Tint the app to the playing cover" (Settings > Looks, off by default).
enum CoverTintRule {
    // A cover colour is worth tinting the whole app with when it is colourful and not near black:
    // brightest channel at least 0.2 and saturation (max - min) / max at least 0.18.
    // Grey, white, black and very dark covers keep the theme's own colours.
    // Examples: (0.8, 0.2, 0.2) yes; (0.6, 0.45, 0.3) yes; (0.5, 0.5, 0.5) no;
    // (0.6, 0.55, 0.5) no (saturation 0.167); (0.1, 0.05, 0.05) no (too dark).
    static func isUseful(_ c: RGBColor) -> Bool {
        let high = max(c.r, c.g, c.b)
        let low = min(c.r, c.g, c.b)
        guard high.isFinite, low.isFinite, high >= 0.2 else { return false }
        return (high - low) / high >= 0.18
    }

    // The colour the whole app takes: nil (the theme's colours) when the setting is off,
    // nothing plays, or the playing cover's colour is not useful.
    static func appTint(enabled: Bool, playing: RGBColor?) -> RGBColor? {
        guard enabled, let playing = playing, isUseful(playing) else { return nil }
        return playing
    }
}

// Settings > Lyrics > Text size. Sizes are points before Dynamic Type.
enum LyricsTextSize: String, CaseIterable, Identifiable {
    case small, standard, large, huge

    var id: String { rawValue }

    static func resolve(_ raw: String?) -> LyricsTextSize {
        guard let raw = raw, let size = LyricsTextSize(rawValue: raw) else { return .standard }
        return size
    }

    var title: String {
        switch self {
        case .small: return "Small"
        case .standard: return "Standard"
        case .large: return "Large"
        case .huge: return "Huge"
        }
    }

    // 0.8, 1, 1.25, 1.5.
    var scale: Double {
        switch self {
        case .small: return 0.8
        case .standard: return 1.0
        case .large: return 1.25
        case .huge: return 1.5
        }
    }

    // The line being sung: 30 at Standard (24, 37.5, 45).
    var currentLine: Double { 30 * scale }
    // The other lines: 26 at Standard (20.8, 32.5, 39).
    var otherLine: Double { 26 * scale }
    // The small second line (translation or backing words): 16 at Standard.
    var subLine: Double { 16 * scale }
}

// Settings > Lyrics > Font.
enum LyricsTextFont: String, CaseIterable, Identifiable {
    case serif     // Newsreader (default, the original look)
    case sans      // the app's text font (Manrope in the Velvet font)
    case rounded   // San Francisco Rounded, bold

    var id: String { rawValue }

    static func resolve(_ raw: String?) -> LyricsTextFont {
        guard let raw = raw, let font = LyricsTextFont(rawValue: raw) else { return .serif }
        return font
    }

    var title: String {
        switch self {
        case .serif: return "Serif"
        case .sans: return "Sans"
        case .rounded: return "Rounded"
        }
    }
}

// Settings > Lyrics > Alignment.
enum LyricsTextAlign: String, CaseIterable, Identifiable {
    case leading   // left-aligned (default, the original look)
    case centre

    var id: String { rawValue }

    static func resolve(_ raw: String?) -> LyricsTextAlign {
        guard let raw = raw, let align = LyricsTextAlign(rawValue: raw) else { return .leading }
        return align
    }

    var title: String {
        switch self {
        case .leading: return "Left"
        case .centre: return "Centre"
        }
    }
}

// Settings > Looks > App icon. The alternate icons are built into the app (Resources).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard, midnight, black, forest, ember, slate

    var id: String { rawValue }

    // The name iOS knows the icon by; nil is the main icon.
    var iconName: String? {
        switch self {
        case .standard: return nil
        case .midnight: return "AppIcon-Midnight"
        case .black: return "AppIcon-Black"
        case .forest: return "AppIcon-Forest"
        case .ember: return "AppIcon-Ember"
        case .slate: return "AppIcon-Slate"
        }
    }

    var title: String {
        switch self {
        case .standard: return "Velvet"
        case .midnight: return "Midnight"
        case .black: return "Black"
        case .forest: return "Forest"
        case .ember: return "Ember"
        case .slate: return "Slate"
        }
    }

    // From UIApplication.alternateIconName. Nil or unknown is the main icon.
    static func from(iconName: String?) -> AppIconChoice {
        guard let name = iconName else { return .standard }
        return allCases.first { $0.iconName == name } ?? .standard
    }
}

// "Turn Now Playing sideways" (Settings > Looks, on by default).
enum NowPlayingSideways {
    static let key = LookKeys.sideways

    // The sideways layout (cover left, song and controls right) is used when the space is wider than tall.
    static func isSideways(width: Double, height: Double) -> Bool {
        return height > 0 && width > height
    }
}
