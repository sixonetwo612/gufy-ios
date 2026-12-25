import Foundation

// Looks per era (Settings > Looks > Looks per era): pick a look for each era. Pairings are saved under
// LookKeys.skinByEra through LookStore.setSkin(_:forEra:) and used when "Look follows the era" is on
// (SkinChoice.skin). This file holds the pure parts of that screen; the view is App/Looks/EraLooksView.swift.

/// Accessibility ids and values of the pairing screen. UI tests use these; no view invents its own.
enum EraPairingIDs {
    /// The link on the Looks page (Look section) that opens the pairing screen. Its accessibilityValue is
    /// `EraPairing.summary(pairedCount:)`.
    static let link = "eraLooksLink"
    /// "Look follows the era" again, at the top of the pairing screen (same setting as skinFollowEraToggle).
    static let follow = "eraLooks.follow"
    /// Shown instead of the list when the library has no albums yet.
    static let empty = "eraLooks.empty"
    /// "Clear all pairings" (only while at least one era is paired; asks first).
    static let clearAll = "eraLooks.clearAll"
    /// One era row (a button that opens the picker). accessibilityValue = the paired look's title, else `mainLook`.
    static func row(_ key: String) -> String { "eraLook.\(key)" }
    /// The picker's "Main look" choice (removes the pairing).
    static let pickMain = "eraPick.main"
    /// One look in the picker, e.g. "eraPick.chain". accessibilityValue = `fitsValue` or `missingArtValue`.
    static func pick(_ skin: LookSkin) -> String { "eraPick.\(skin.rawValue)" }

    static let mainLook = "Main look"
    static let fitsValue = "Has its art"
    static let missingArtValue = "Missing its art"
}

/// One row of the pairing screen: one era (several albums can share an era title).
struct EraPairingRow: Equatable, Identifiable {
    /// SkinChoice.eraKey(title): the key in LookKeys.skinByEra.
    var key: String
    /// The era's title as first seen (input order), not folded.
    var title: String
    /// Ids of the albums in this era, in input order.
    var albumIDs: [String]
    /// The look this era is paired to; nil = no pairing (the main look draws it).
    var paired: LookSkin?

    var id: String { key }
}

enum EraPairing {
    /// The rows for the pairing screen, one per era key, in the order eras first appear in `eras`
    /// (callers pass Home's newest-first order). A title that is empty after trimming is skipped.
    /// `paired` comes from `byEra[key]` through LookSkin(rawValue:); an unknown name gives nil.
    /// Examples:
    /// - eras [("Fake era","a1"), ("Night Orchard","a2"), ("fake ERA","a3")], byEra ["fake era": "chain"]
    ///   -> [Row(key "fake era", title "Fake era", albumIDs ["a1","a3"], paired .chain),
    ///       Row(key "night orchard", title "Night Orchard", albumIDs ["a2"], paired nil)]
    /// - eras [("  ","a1"), ("2093","a2")], byEra ["2093": "disco"] -> [Row("2093", "2093", ["a2"], nil)]
    /// - eras [("AftërLyfe","a1")], byEra ["afterlyfe": "classic"] -> [Row("afterlyfe", "AftërLyfe", ["a1"], .classic)]
    /// - eras [] -> []
    static func rows(eras: [(title: String, albumID: String)], byEra: [String: String]) -> [EraPairingRow] {
        var out: [EraPairingRow] = []
        var at: [String: Int] = [:]
        for era in eras {
            let title = era.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let key = SkinChoice.eraKey(title)
            if let i = at[key] {
                out[i].albumIDs.append(era.albumID)
            } else {
                at[key] = out.count
                out.append(EraPairingRow(key: key, title: title, albumIDs: [era.albumID],
                                         paired: byEra[key].flatMap(LookSkin.init(rawValue:))))
            }
        }
        return out
    }

    /// The picker's two groups, each in LookSkin.allCases order (classic included): looks that have at least
    /// one of their art kinds for this era (LookSkin.suits), then the rest.
    /// Examples: full art (scene, figure, logo, pendant) -> fits = all 14, others = [];
    /// pendant only -> fits [classic, chain, wheel, contactSheet, time, pocket, halo],
    ///   others [sandwich, jewelCase, titleCard, lineup, roster, xray, stencil];
    /// no art -> fits [classic, contactSheet, time, pocket, halo], others the other 9.
    static func pickerGroups(art: EraArtAvailability) -> (fits: [LookSkin], others: [LookSkin]) {
        let all = LookSkin.allCases
        return (all.filter { $0.suits(art) }, all.filter { !$0.suits(art) })
    }

    /// The Looks page link's value. Examples: 0 -> "None paired"; 1 -> "1 era"; 3 -> "3 eras".
    static func summary(pairedCount: Int) -> String {
        switch pairedCount {
        case ...0: return "None paired"
        case 1: return "1 era"
        default: return "\(pairedCount) eras"
        }
    }

    /// The pairing the picker writes, and whether "Look follows the era" must switch on with it.
    /// Picking a look turns following on (else the choice would silently do nothing); picking Main look
    /// (nil) leaves the switch as it is. Examples: (.chain, follow off) -> (.chain, true);
    /// (.chain, on) -> (.chain, false); (nil, off) -> (nil, false).
    static func pick(_ skin: LookSkin?, followOn: Bool) -> (skin: LookSkin?, turnFollowOn: Bool) {
        (skin, skin != nil && !followOn)
    }
}
