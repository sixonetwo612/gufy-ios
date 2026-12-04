import Foundation

// The AutoMix "Style" setting (Settings > Sound): one choice that sets several of the server's
// blend options at once. This file holds the one rule that turns a style into options.
//
//   Smooth  - today's defaults; "Longer blends" follows its switch.
//   DJ      - longer blends, key matching, ways out and voice trading all on. (The summary shown
//             to the user only promises the ways out: echoes, sweeps and quick cuts.)
//   Natural - tempo matching off (songs keep their own speed); "Longer blends" follows its switch.
enum AutoMixStyle: String, CaseIterable, Identifiable {
    case smooth, dj, natural

    var id: String { rawValue }

    // The name shown in the picker.
    var title: String {
        switch self {
        case .smooth: return "Smooth"
        case .dj: return "DJ"
        case .natural: return "Natural"
        }
    }

    // One line shown under the picker.
    var summary: String {
        switch self {
        case .smooth: return "Beat-matched and gentle."
        case .dj: return "Echoes, sweeps and quick cuts when songs don't match."
        case .natural: return "Songs keep their own speed."
        }
    }

    // DJ is always long, so the "Longer blends" switch is hidden for it.
    var usesLongerBlendsSwitch: Bool { self != .dj }

    // The options sent to the server. `longerBlends` is the "Longer blends" switch.
    func options(longerBlends: Bool) -> AutoMixOptions {
        var options = AutoMixOptions()
        switch self {
        case .smooth:
            options.longBlends = longerBlends
        case .dj:
            options.longBlends = true
            options.keyShift = true
            options.waysOut = true
            options.autoTrade = true
        case .natural:
            options.matchTempo = false
            options.longBlends = longerBlends
        }
        return options
    }
}
