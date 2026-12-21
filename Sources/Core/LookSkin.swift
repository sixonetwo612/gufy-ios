import Foundation

// Looks as quick-swap themes (DESIGN.md "Looks as themes: the plan for the app").
// A skin is the second look choice beside the colour theme (LookTheme): it redraws Now Playing,
// the album page and Home from three shared screen models (Sources/App/Skins/SkinModels.swift).
// Pure values only; the app reads them through LookStore.
//
// Rules that must always hold:
// - Classic is the default and means today's screens, drawn by today's views, unchanged.
// - A skin is saved by its raw value (the name) under LookKeys.skin; unknown or missing is classic.
// - A skin that is not built yet is never drawn: `drawn` falls back to classic.
// - Missing art never breaks a skin: every art slot resolves to something that exists (SkinArtFallback).

enum LookSkin: String, CaseIterable, Identifiable {
    case classic
    case sandwich
    case chain
    case jewelCase = "case"
    case wheel
    case titleCard = "titlecard"
    case contactSheet = "contact"
    case lineup
    case time
    case roster
    case xray
    case pocket
    case stencil
    case halo

    var id: String { rawValue }

    /// Anything unknown or missing is classic. Examples: "wheel" -> .wheel, "case" -> .jewelCase,
    /// "Wheel" -> .classic (names are exact), nil -> .classic.
    static func resolve(_ raw: String?) -> LookSkin {
        guard let raw = raw, let skin = LookSkin(rawValue: raw) else { return .classic }
        return skin
    }

    /// The 13 looks in the mockups' order (classic is not one of them).
    static var looks: [LookSkin] { allCases.filter { $0 != .classic } }

    /// The skins that have views in this build. Classic plus Sandwich, Chain, Case, Wheel, Title card, Contact sheet,
    /// Lineup, Pocket, Stencil, Halo.
    static let built: Set<LookSkin> = [.classic, .sandwich, .chain, .jewelCase, .wheel, .titleCard, .contactSheet, .lineup,
                                       .pocket, .stencil, .halo]

    var isBuilt: Bool { LookSkin.built.contains(self) }

    /// What is actually drawn: the skin itself when built, else classic.
    var drawn: LookSkin { isBuilt ? self : .classic }

    /// The mockup number, 1...13 (round 3 folder names); 0 for classic.
    var number: Int {
        guard let i = LookSkin.looks.firstIndex(of: self) else { return 0 }
        return i + 1
    }

    /// The owner-facing name.
    var title: String {
        switch self {
        case .classic: return "Classic"
        case .sandwich: return "Sandwich"
        case .chain: return "Chain"
        case .jewelCase: return "Case"
        case .wheel: return "Wheel"
        case .titleCard: return "Title card"
        case .contactSheet: return "Contact sheet"
        case .lineup: return "Lineup"
        case .time: return "Time"
        case .roster: return "Roster"
        case .xray: return "X-ray"
        case .pocket: return "Pocket"
        case .stencil: return "Stencil"
        case .halo: return "Halo"
        }
    }

    /// One line under the name on the swap screen.
    var tagline: String {
        switch self {
        case .classic: return "The everyday Gufy screens"
        case .sandwich: return "Scene, logo and figure in three layers"
        case .chain: return "Every era hangs on its chain"
        case .jewelCase: return "A tower of logo spines"
        case .wheel: return "A glass ring of pendants"
        case .titleCard: return "The song as a film title"
        case .contactSheet: return "Every cover on one sheet"
        case .lineup: return "The era's faces in a row"
        case .time: return "The eras on a timeline"
        case .roster: return "The artist's roster"
        case .xray: return "See through the art"
        case .pocket: return "A modern pocket player"
        case .stencil: return "The logo cut out of the art"
        case .halo: return "A halo of light around the art"
        }
    }

    /// The bundled font family the look's titles and text use (nil = the app's own font).
    /// The font files live in Sources/App/Skins/Kit/Fonts; a missing font falls back to the system font.
    var fontFamily: String? {
        switch self {
        case .classic: return nil
        case .sandwich: return "Schibsted Grotesk"
        case .chain: return "Geist"
        case .jewelCase: return "Archivo"
        case .wheel: return "Bricolage Grotesque"
        case .titleCard: return "Sofia Sans Extra Condensed"
        case .lineup: return "Archivo"
        case .halo: return "Inter Tight"
        case .contactSheet: return "Inter Tight"
        case .pocket: return "Schibsted Grotesk"
        case .stencil: return "Big Shoulders Display"
        default: return nil
        }
    }

    /// The art a look is built around. The picker greys a look out for an era that lacks ALL of it
    /// (the look still works there, through the fallbacks, but loses its point).
    var needs: Set<SkinArtSlot> {
        switch self {
        case .classic: return []
        case .sandwich: return [.figure, .scene]
        case .chain: return [.pendant]
        case .jewelCase: return [.logo]
        case .wheel: return [.pendant]
        case .titleCard: return [.scene, .logo]
        case .contactSheet: return [.cover]
        case .lineup: return [.figure]
        case .time: return [.cover]
        case .roster: return [.figure]
        case .xray: return [.figure]
        case .pocket: return [.cover]
        case .stencil: return [.logo, .scene]
        case .halo: return [.cover]
        }
    }

    /// True when the era has at least one of the art kinds this look needs (or the look needs none).
    /// Examples: Chain with a pendant -> true; Chain without pendant -> false; Sandwich with only a scene -> true;
    /// classic -> always true; Contact sheet -> always true (every era has a cover).
    func suits(_ art: EraArtAvailability) -> Bool {
        let needs = self.needs
        if needs.isEmpty { return true }
        return needs.contains { art.has($0) }
    }
}

/// The art places a skin draws into.
enum SkinArtSlot: String, CaseIterable, Hashable {
    case scene     // the wide background (banner.scene)
    case figure    // the transparent cut-out figure (banner.art)
    case logo      // the name logo (logo.motion / logo.still)
    case pendant   // the era's piece of jewellery (ArtAlbum.pendant)
    case cover     // the album cover (moving cover, else the library's still cover)
}

/// What an era really has, worked out from its ArtAlbum (nil art = nothing but the library cover).
struct EraArtAvailability: Equatable {
    var scene = false
    var figure = false
    var logo = false
    var pendant = false
    var movingCover = false

    /// The library always has a still cover (or its placeholder), so `.cover` is always true.
    func has(_ slot: SkinArtSlot) -> Bool {
        switch slot {
        case .scene: return scene
        case .figure: return figure
        case .logo: return logo
        case .pendant: return pendant
        case .cover: return true
        }
    }

    init(scene: Bool = false, figure: Bool = false, logo: Bool = false, pendant: Bool = false, movingCover: Bool = false) {
        self.scene = scene; self.figure = figure; self.logo = logo; self.pendant = pendant; self.movingCover = movingCover
    }

    /// From an album's art. `artOn` false ("Your art" off) means nothing but the library cover.
    init(_ art: ArtAlbum?, artOn: Bool = true) {
        guard artOn, let art = art else { return }
        scene = art.banner?.scene != nil
        figure = art.banner?.art != nil
        logo = art.logo?.still != nil || art.logo?.motion != nil
        pendant = art.pendant != nil
        movingCover = !art.covers.isEmpty
    }
}

/// What actually gets drawn in a slot after the fallbacks.
enum SkinArtSource: Equatable {
    case scene          // banner.scene
    case blurredCover   // the cover, enlarged, blurred and darkened (stands in for a scene)
    case figure         // banner.art
    case logo           // the name logo
    case titleText      // the album title as text in the look's font (stands in for a logo)
    case pendant        // ArtAlbum.pendant
    case movingCover    // ArtAlbum.covers[0]
    case stillCover     // the library's still cover (CoverView with the Plex thumb)
}

enum SkinArtFallback {
    /// The fallback chain for every slot. The first one the era has wins:
    /// - scene:   scene -> blurredCover
    /// - figure:  figure -> movingCover -> stillCover   (no figure for an era means the cover is used)
    /// - logo:    logo -> titleText
    /// - pendant: pendant -> figure -> movingCover -> stillCover
    /// - cover:   movingCover -> stillCover
    /// Examples: figure with only a moving cover -> .movingCover; pendant with figure but no pendant -> .figure;
    /// scene with nothing -> .blurredCover; logo with nothing -> .titleText.
    static func source(for slot: SkinArtSlot, in art: EraArtAvailability) -> SkinArtSource {
        let cover: SkinArtSource = art.movingCover ? .movingCover : .stillCover
        switch slot {
        case .scene: return art.scene ? .scene : .blurredCover
        case .figure: return art.figure ? .figure : cover
        case .logo: return art.logo ? .logo : .titleText
        case .pendant: return art.pendant ? .pendant : (art.figure ? .figure : cover)
        case .cover: return cover
        }
    }
}

/// Which skin draws the screens right now.
enum SkinChoice {
    /// The key an era is stored under in LookKeys.skinByEra: trimmed, case and accents folded.
    /// Examples: "AftërLyfe" -> "afterlyfe"; "  2093 " -> "2093"; "LYFESTYLE V2" -> "lyfestyle v2".
    static func eraKey(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }

    /// The skin to draw. With "Look follows the era" on and the playing era paired to a skin, that skin;
    /// otherwise the chosen one. Either way through `drawn`, so an unbuilt skin draws classic.
    /// Examples: chosen .wheel, follow off -> .wheel; chosen .wheel, follow on, byEra ["2093": "chain"],
    /// era "2093" -> .chain; same but era "AftërLyfe" (not paired) -> .wheel; follow on, era nil -> chosen;
    /// paired to an unknown name ("disco") -> chosen; paired to an unbuilt look (.xray) -> .classic.
    /// The era map as saved under LookKeys.skinByEra (a JSON object string, so settings backup carries it).
    /// Bad or missing JSON, or non-string values, give an empty map / are dropped.
    /// Examples: #"{"2093":"chain"}"# -> ["2093": "chain"]; nil -> [:]; "oops" -> [:]; #"{"a":1,"b":"wheel"}"# -> ["b": "wheel"].
    static func decodeByEra(_ raw: String?) -> [String: String] {
        guard let data = raw?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object.compactMapValues { $0 as? String }
    }

    /// The map as a JSON object string with sorted keys. Example: ["b": "wheel", "a": "chain"] -> #"{"a":"chain","b":"wheel"}"#.
    static func encodeByEra(_ map: [String: String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: map, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    static func skin(chosen: LookSkin, followEra: Bool, byEra: [String: String], era: String?) -> LookSkin {
        if followEra, let era = era, let raw = byEra[eraKey(era)], let paired = LookSkin(rawValue: raw) {
            return paired.drawn
        }
        return chosen.drawn
    }
}
