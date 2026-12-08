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
// - Defaults are the original look: Velvet theme, Velvet fonts, not flat, no cover tint.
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
        sizeObserver = NotificationCenter.default.addObserver(
            forName: UIContentSizeCategory.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.textSizeRevision += 1
        }
    }

    var palette: LookPalette { theme.palette }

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
        refreshAppTint()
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
