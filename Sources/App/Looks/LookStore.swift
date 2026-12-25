import SwiftUI
import UIKit
import Observation

// The looks picked in Settings > Looks (theme, font, flat mode, cover tint), read by every
// Velvet colour and font. It is @Observable: a view whose body reads `Velvet.Color.text` or
// `Velvet.Font.body` reads this store, so SwiftUI redraws it when the look changes, with no
// change at the call site. Only change it on the main thread (the setters are called from
// Settings and from the root view).
//
// Rules that must always hold:
// - Defaults are the original look: Velvet theme, Velvet fonts, not flat, no cover tint, classic skin,
//   "Look follows the era" off, no era pairings.
// - `appTint` is only ever CoverTintRule.appTint(enabled: coverTint, playing: <playing cover colour>);
//   it changes when the playing album changes, never on a timer.
// - Each property is only written when its value really changes, so views are not redrawn for nothing.
@Observable
final class LookStore {
    static let shared = LookStore()

    private(set) var theme: LookTheme
    private(set) var font: LookFont
    private(set) var flat: Bool
    private(set) var coverTint: Bool
    // Looks as themes (Sources/Core/LookSkin.swift). `skin` is the chosen look as saved; draw with
    // `skin(forEra:)`, which applies "Look follows the era" and the unbuilt-look fallback.
    private(set) var skin: LookSkin
    private(set) var skinFollowsEra: Bool
    private(set) var skinByEra: [String: String]
    // "Shuffle looks": a new look each time another album starts (LookShuffleWatcher rolls it; rules in LookShuffle).
    private(set) var skinShuffle: Bool
    // The Saver look (LookKeys.saver): pure black palette and every screen still (StillRule). Views read the
    // combined flag `@Environment(\.stillLook)` (Sources/App/Looks/StillLook.swift), not this property.
    private(set) var saver: Bool
    // The playing cover's colour when "Tint the app" is on and the colour is useful, else nil.
    private(set) var appTint: RGBColor? = nil
    // Bumped when the system text size changes, so fonts made from system fonts are worked out again.
    private(set) var textSizeRevision = 0

    private let defaults: UserDefaults
    @ObservationIgnored private var playingTint: RGBColor? = nil
    @ObservationIgnored private var sizeObserver: NSObjectProtocol? = nil

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = LookTheme.resolve(defaults.string(forKey: LookKeys.theme))
        font = LookFont.resolve(defaults.string(forKey: LookKeys.font))
        flat = defaults.bool(forKey: LookKeys.flat)
        coverTint = defaults.bool(forKey: LookKeys.coverTint)
        skin = LookSkin.resolve(defaults.string(forKey: LookKeys.skin))
        skinFollowsEra = defaults.bool(forKey: LookKeys.skinFollowsEra)
        skinByEra = SkinChoice.decodeByEra(defaults.string(forKey: LookKeys.skinByEra))
        skinShuffle = defaults.bool(forKey: LookKeys.skinShuffle)
        saver = defaults.bool(forKey: LookKeys.saver)
        sizeObserver = NotificationCenter.default.addObserver(
            forName: UIContentSizeCategory.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.textSizeRevision += 1
        }
    }

    // Saver on: the pure black palette, whatever theme is chosen (the chosen theme comes back when Saver is off).
    var palette: LookPalette { saver ? LookTheme.black.palette : theme.palette }

    // After a settings restore: read the four look settings from storage again (each changes only when it differs).
    func reloadFromDefaults() {
        let newTheme = LookTheme.resolve(defaults.string(forKey: LookKeys.theme))
        let newFont = LookFont.resolve(defaults.string(forKey: LookKeys.font))
        if theme != newTheme { theme = newTheme }
        if font != newFont { font = newFont }
        let newFlat = defaults.bool(forKey: LookKeys.flat)
        if flat != newFlat { flat = newFlat }
        let newTint = defaults.bool(forKey: LookKeys.coverTint)
        if coverTint != newTint { coverTint = newTint }
        let newSkin = LookSkin.resolve(defaults.string(forKey: LookKeys.skin))
        if skin != newSkin { skin = newSkin }
        let newFollow = defaults.bool(forKey: LookKeys.skinFollowsEra)
        if skinFollowsEra != newFollow { skinFollowsEra = newFollow }
        let newByEra = SkinChoice.decodeByEra(defaults.string(forKey: LookKeys.skinByEra))
        if skinByEra != newByEra { skinByEra = newByEra }
        let newShuffle = defaults.bool(forKey: LookKeys.skinShuffle)
        if skinShuffle != newShuffle { skinShuffle = newShuffle }
        let newSaver = defaults.bool(forKey: LookKeys.saver)
        if saver != newSaver { saver = newSaver }
        refreshAppTint()
    }

    // The skin that draws the screens for an era (nil = unknown era). Always a built skin.
    func skin(forEra era: String?) -> LookSkin {
        SkinChoice.skin(chosen: skin, followEra: skinFollowsEra, byEra: skinByEra, era: era)
    }

    func setSkin(_ value: LookSkin) {
        defaults.set(value.rawValue, forKey: LookKeys.skin)
        if skin != value { skin = value }
    }

    // Switching "Shuffle looks" on picks a new look at once, so the switch visibly does something.
    func setSkinShuffle(_ value: Bool) {
        defaults.set(value, forKey: LookKeys.skinShuffle)
        guard skinShuffle != value else { return }
        skinShuffle = value
        if value { rollSkin() }
    }

    // Another look than the one now (LookShuffle.next). `roll` is 0..<1; tests pass a fixed one.
    func rollSkin(roll: Double = .random(in: 0..<1)) {
        setSkin(LookShuffle.next(after: skin, roll: roll))
    }

    func setSkinFollowsEra(_ value: Bool) {
        defaults.set(value, forKey: LookKeys.skinFollowsEra)
        if skinFollowsEra != value { skinFollowsEra = value }
    }

    // Pairs an era with a look (nil removes the pairing). Keyed by SkinChoice.eraKey(era).
    func setSkin(_ value: LookSkin?, forEra era: String) {
        var next = skinByEra
        next[SkinChoice.eraKey(era)] = value?.rawValue
        defaults.set(SkinChoice.encodeByEra(next), forKey: LookKeys.skinByEra)
        if skinByEra != next { skinByEra = next }
    }

    func setSaver(_ value: Bool) {
        defaults.set(value, forKey: LookKeys.saver)
        if saver != value { saver = value }
    }

    func setTheme(_ value: LookTheme) {
        defaults.set(value.rawValue, forKey: LookKeys.theme)
        if theme != value { theme = value }
    }

    func setFont(_ value: LookFont) {
        defaults.set(value.rawValue, forKey: LookKeys.font)
        if font != value { font = value }
    }

    func setFlat(_ value: Bool) {
        defaults.set(value, forKey: LookKeys.flat)
        if flat != value { flat = value }
    }

    func setCoverTint(_ value: Bool) {
        defaults.set(value, forKey: LookKeys.coverTint)
        if coverTint != value { coverTint = value }
        refreshAppTint()
    }

    // The root view calls this when the playing cover's colour is known (nil when nothing plays).
    func setPlayingTint(_ value: RGBColor?) {
        playingTint = value
        refreshAppTint()
    }

    private func refreshAppTint() {
        let next = CoverTintRule.appTint(enabled: coverTint, playing: playingTint)
        if next != appTint { appTint = next }
    }
}
