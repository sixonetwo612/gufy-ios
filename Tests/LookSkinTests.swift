import XCTest
@testable import GufyPlayer

// Pins the looks-as-themes rules (Sources/Core/LookSkin.swift, the skin part of LookStore).
final class LookSkinTests: XCTestCase {

    // MARK: LookSkin

    func testThirteenLooksPlusClassic() {
        XCTAssertEqual(LookSkin.allCases.count, 14)
        XCTAssertEqual(LookSkin.looks.count, 13)
        XCTAssertFalse(LookSkin.looks.contains(.classic))
        XCTAssertEqual(LookSkin.sandwich.number, 1)
        XCTAssertEqual(LookSkin.wheel.number, 4)
        XCTAssertEqual(LookSkin.halo.number, 13)
        XCTAssertEqual(LookSkin.classic.number, 0)
    }

    func testResolveIsExactAndDefaultsToClassic() {
        XCTAssertEqual(LookSkin.resolve("wheel"), .wheel)
        XCTAssertEqual(LookSkin.resolve("case"), .jewelCase)
        XCTAssertEqual(LookSkin.resolve("Wheel"), .classic)
        XCTAssertEqual(LookSkin.resolve(""), .classic)
        XCTAssertEqual(LookSkin.resolve(nil), .classic)
    }

    func testNamesAreStable() {
        // Saved names must never change: they live in people's settings and backups.
        XCTAssertEqual(LookSkin.allCases.map(\.rawValue),
                       ["classic", "sandwich", "chain", "case", "wheel", "titlecard", "contact", "lineup",
                        "time", "roster", "xray", "pocket", "stencil", "halo"])
    }

    func testUnbuiltLooksDrawClassic() {
        XCTAssertEqual(LookSkin.built, [.classic, .sandwich, .chain, .jewelCase, .wheel, .titleCard, .contactSheet, .lineup,
                                        .pocket, .stencil, .halo])
        XCTAssertEqual(LookSkin.stencil.drawn, .stencil)
        XCTAssertEqual(LookSkin.wheel.drawn, .wheel)
        XCTAssertEqual(LookSkin.halo.drawn, .halo)
        XCTAssertEqual(LookSkin.xray.drawn, .classic)
        for skin in LookSkin.allCases {
            XCTAssertTrue(skin.drawn.isBuilt, "\(skin) draws an unbuilt skin")
        }
    }

    func testSuitsNeedsAnyOfItsArt() {
        let nothing = EraArtAvailability()
        XCTAssertTrue(LookSkin.classic.suits(nothing))
        XCTAssertTrue(LookSkin.contactSheet.suits(nothing))
        XCTAssertFalse(LookSkin.chain.suits(nothing))
        XCTAssertTrue(LookSkin.chain.suits(EraArtAvailability(pendant: true)))
        XCTAssertTrue(LookSkin.sandwich.suits(EraArtAvailability(scene: true)))
        XCTAssertFalse(LookSkin.sandwich.suits(EraArtAvailability(logo: true)))
    }

    // MARK: fallbacks

    func testFallbacksWithNoArt() {
        let a = EraArtAvailability()
        XCTAssertEqual(SkinArtFallback.source(for: .scene, in: a), .blurredCover)
        XCTAssertEqual(SkinArtFallback.source(for: .figure, in: a), .stillCover)
        XCTAssertEqual(SkinArtFallback.source(for: .logo, in: a), .titleText)
        XCTAssertEqual(SkinArtFallback.source(for: .pendant, in: a), .stillCover)
        XCTAssertEqual(SkinArtFallback.source(for: .cover, in: a), .stillCover)
    }

    func testFallbacksWithAllArt() {
        let a = EraArtAvailability(scene: true, figure: true, logo: true, pendant: true, movingCover: true)
        XCTAssertEqual(SkinArtFallback.source(for: .scene, in: a), .scene)
        XCTAssertEqual(SkinArtFallback.source(for: .figure, in: a), .figure)
        XCTAssertEqual(SkinArtFallback.source(for: .logo, in: a), .logo)
        XCTAssertEqual(SkinArtFallback.source(for: .pendant, in: a), .pendant)
        XCTAssertEqual(SkinArtFallback.source(for: .cover, in: a), .movingCover)
    }

    func testFallbackChainsInOrder() {
        XCTAssertEqual(SkinArtFallback.source(for: .figure, in: EraArtAvailability(movingCover: true)), .movingCover)
        XCTAssertEqual(SkinArtFallback.source(for: .pendant, in: EraArtAvailability(figure: true, movingCover: true)), .figure)
        XCTAssertEqual(SkinArtFallback.source(for: .pendant, in: EraArtAvailability(movingCover: true)), .movingCover)
    }

    func testAvailabilityFromArt() {
        let asset = ArtAsset.testStill
        let full = ArtAlbum(artist: "A", album: "B", keys: [], base: "b", covers: [asset],
                            banner: ArtBanner(scene: asset, art: asset), logo: ArtLogo(still: asset, motion: nil),
                            pendant: asset)
        XCTAssertEqual(EraArtAvailability(full),
                       EraArtAvailability(scene: true, figure: true, logo: true, pendant: true, movingCover: true))
        XCTAssertEqual(EraArtAvailability(full, artOn: false), EraArtAvailability())
        XCTAssertEqual(EraArtAvailability(nil), EraArtAvailability())
        let logoOnly = ArtAlbum(artist: "A", album: "B", keys: [], base: "b", logo: ArtLogo(still: nil, motion: asset))
        XCTAssertEqual(EraArtAvailability(logoOnly), EraArtAvailability(logo: true))
    }

    func testPendantDecodesAndIsOptional() throws {
        let with = #"{"artist":"A","album":"B","keys":["b"],"base":"b","pendant":"# + ArtAsset.testStillJSON + "}"
        let without = #"{"artist":"A","album":"B","keys":["b"],"base":"b"}"#
        let a = try JSONDecoder().decode(ArtAlbum.self, from: Data(with.utf8))
        let b = try JSONDecoder().decode(ArtAlbum.self, from: Data(without.utf8))
        XCTAssertEqual(a.pendant?.sha256, ArtAsset.testStill.sha256)
        XCTAssertNil(b.pendant)
        let bad = #"{"artist":"A","album":"B","keys":["b"],"base":"b","pendant":{"oops":1}}"#
        XCTAssertNil(try JSONDecoder().decode(ArtAlbum.self, from: Data(bad.utf8)).pendant)
    }

    // MARK: choice

    func testEraKeyFoldsCaseAndAccents() {
        XCTAssertEqual(SkinChoice.eraKey("AftërLyfe"), "afterlyfe")
        XCTAssertEqual(SkinChoice.eraKey("  2093 "), "2093")
        XCTAssertEqual(SkinChoice.eraKey("LYFESTYLE V2"), "lyfestyle v2")
    }

    func testChoiceFollowsTheEraOnlyWhenAsked() {
        let byEra = ["2093": "chain", "afterlyfe": "xray", "lyfestyle": "disco"]
        XCTAssertEqual(SkinChoice.skin(chosen: .wheel, followEra: false, byEra: byEra, era: "2093"), .wheel)
        XCTAssertEqual(SkinChoice.skin(chosen: .wheel, followEra: true, byEra: byEra, era: "2093"), .chain)
        XCTAssertEqual(SkinChoice.skin(chosen: .wheel, followEra: true, byEra: byEra, era: "Up 2 Më"), .wheel)
        XCTAssertEqual(SkinChoice.skin(chosen: .wheel, followEra: true, byEra: byEra, era: nil), .wheel)
        XCTAssertEqual(SkinChoice.skin(chosen: .wheel, followEra: true, byEra: byEra, era: "LYFESTYLE"), .wheel)
        XCTAssertEqual(SkinChoice.skin(chosen: .wheel, followEra: true, byEra: byEra, era: "AftërLyfe"), .classic)
        XCTAssertEqual(SkinChoice.skin(chosen: .pocket, followEra: false, byEra: [:], era: nil), .classic)
    }

    // MARK: text

    func testSplitVersion() {
        func check(_ input: String, _ title: String, _ version: String?, line: UInt = #line) {
            let r = SkinText.splitVersion(input)
            XCTAssertEqual(r.title, title, line: line)
            XCTAssertEqual(r.version, version, line: line)
        }
        check("Psycho CEO [V2]", "Psycho CEO", "V2")
        check("Face The Flamë [V2]", "Face The Flamë", "V2")
        check("Poppin", "Poppin", nil)
        check("[V2]", "[V2]", nil)
        check("A [b] c", "A [b] c", nil)
        check("Song []", "Song []", nil)
    }

    func testClockAndRemaining() {
        XCTAssertEqual(SkinText.clock(0), "0:00")
        XCTAssertEqual(SkinText.clock(72), "1:12")
        XCTAssertEqual(SkinText.clock(225.9), "3:45")
        XCTAssertEqual(SkinText.clock(3725), "1:02:05")
        XCTAssertEqual(SkinText.clock(-3), "0:00")
        XCTAssertEqual(SkinText.clock(.nan), "0:00")
        XCTAssertEqual(SkinText.remaining(elapsed: 72, duration: 225), "-2:33")
        XCTAssertEqual(SkinText.remaining(elapsed: 300, duration: 225), "-0:00")
        XCTAssertEqual(SkinText.remaining(elapsed: 0, duration: 0), "-0:00")
    }

    func testAlbumFacts() {
        XCTAssertEqual(SkinText.albumFacts(songs: 21, totalSeconds: 3720), "21 songs, 1 hr 2 min")
        XCTAssertEqual(SkinText.albumFacts(songs: 1, totalSeconds: 170), "1 song, 3 min")
        XCTAssertEqual(SkinText.albumFacts(songs: 22, totalSeconds: 4200), "22 songs, 1 hr 10 min")
        XCTAssertEqual(SkinText.albumFacts(songs: 12, totalSeconds: 3600), "12 songs, 1 hr")
        XCTAssertEqual(SkinText.albumFacts(songs: 2144, totalSeconds: 0), "2,144 songs")
        XCTAssertEqual(SkinText.albumFacts(songs: 3, totalSeconds: 20), "3 songs, 1 min")
    }

    func testEraMapIsSavedAsJSON() {
        XCTAssertEqual(SkinChoice.decodeByEra(#"{"2093":"chain"}"#), ["2093": "chain"])
        XCTAssertEqual(SkinChoice.decodeByEra(nil), [:])
        XCTAssertEqual(SkinChoice.decodeByEra("oops"), [:])
        XCTAssertEqual(SkinChoice.decodeByEra(#"{"a":1,"b":"wheel"}"#), ["b": "wheel"])
        XCTAssertEqual(SkinChoice.encodeByEra(["b": "wheel", "a": "chain"]), #"{"a":"chain","b":"wheel"}"#)
        XCTAssertEqual(SkinChoice.encodeByEra([:]), "{}")
    }

    func testBackupCarriesTheLook() {
        XCTAssertTrue(SettingsBackup.isCarried("look.skin"))
        XCTAssertTrue(SettingsBackup.isCarried("look.skinFollowsEra"))
        XCTAssertTrue(SettingsBackup.isCarried("look.skinByEra"))
    }

    // MARK: LookStore

    private func freshDefaults() -> UserDefaults {
        let name = "LookSkinTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testStoreStartsClassic() {
        let store = LookStore(defaults: freshDefaults())
        XCTAssertEqual(store.skin, .classic)
        XCTAssertFalse(store.skinFollowsEra)
        XCTAssertEqual(store.skinByEra, [:])
        XCTAssertEqual(store.skin(forEra: "2093"), .classic)
    }

    func testStoreSavesTheSkinByName() {
        let defaults = freshDefaults()
        let store = LookStore(defaults: defaults)
        store.setSkin(.jewelCase)
        XCTAssertEqual(defaults.string(forKey: "look.skin"), "case")
        store.setSkinFollowsEra(true)
        store.setSkin(.chain, forEra: "AftërLyfe")
        XCTAssertEqual(defaults.string(forKey: "look.skinByEra"), #"{"afterlyfe":"chain"}"#)
        let again = LookStore(defaults: defaults)
        XCTAssertEqual(again.skin, .jewelCase)
        XCTAssertTrue(again.skinFollowsEra)
        XCTAssertEqual(again.skin(forEra: "Afterlyfe"), .chain)
        XCTAssertEqual(again.skin(forEra: "2093"), .jewelCase)
        again.setSkin(nil, forEra: "afterlyfe")
        XCTAssertEqual(again.skinByEra, [:])
    }

    func testStoreReloadPicksUpARestoredSkin() {
        let defaults = freshDefaults()
        let store = LookStore(defaults: defaults)
        defaults.set("wheel", forKey: "look.skin")
        defaults.set(true, forKey: "look.skinFollowsEra")
        store.reloadFromDefaults()
        XCTAssertEqual(store.skin, .wheel)
        XCTAssertTrue(store.skinFollowsEra)
    }
}

extension ArtAsset {
    static let testStillJSON = #"{"sha256":"\#(String(repeating: "a", count: 64))","type":"png","w":10,"h":10,"alpha":"none","bytes":1}"#
    static var testStill: ArtAsset { try! JSONDecoder().decode(ArtAsset.self, from: Data(testStillJSON.utf8)) }
}
