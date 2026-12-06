import XCTest
@testable import GufyPlayer

// The Style setting: what each style asks the server for, and the blend name that gives.
final class AutoMixStyleTests: XCTestCase {
    private func name(_ style: AutoMixStyle, long: Bool) -> String {
        return AutoMixKey.settings(rate: 44100, options: style.options(longerBlends: long))
    }

    func testSmoothIsTodaysDefaultsAndNames() {
        XCTAssertEqual(AutoMixStyle.smooth.options(longerBlends: false), AutoMixOptions())
        XCTAssertEqual(name(.smooth, long: false), "v7p10_44100_11_nokey_200010_free_auto")
        // Same name as the old "Longer blends" on.
        XCTAssertEqual(name(.smooth, long: true), "v7p10_44100_11_nokey_201010_free_auto")
    }

    func testDJIgnoresTheLongerBlendsSwitch() {
        let expected = "v7p10_44100_11_nokey_211111_free_auto"
        XCTAssertEqual(name(.dj, long: false), expected)
        XCTAssertEqual(name(.dj, long: true), expected)
        let o = AutoMixStyle.dj.options(longerBlends: false)
        XCTAssertTrue(o.longBlends && o.keyShift && o.waysOut && o.autoTrade)
        XCTAssertTrue(o.trimSilence && o.matchTempo && o.tightBeats)
        XCTAssertFalse(o.models)
        XCTAssertFalse(AutoMixStyle.dj.usesLongerBlendsSwitch)
    }

    func testNaturalTurnsTempoMatchingOff() {
        XCTAssertEqual(name(.natural, long: false), "v7p10_44100_10_nokey_200010_free_auto")
        XCTAssertEqual(name(.natural, long: true), "v7p10_44100_10_nokey_201010_free_auto")
        var o = AutoMixOptions()
        o.matchTempo = false
        XCTAssertEqual(AutoMixStyle.natural.options(longerBlends: false), o)
    }

    func testOnlySmoothAndNaturalShowTheSwitch() {
        XCTAssertTrue(AutoMixStyle.smooth.usesLongerBlendsSwitch)
        XCTAssertTrue(AutoMixStyle.natural.usesLongerBlendsSwitch)
        XCTAssertFalse(AutoMixStyle.quick.usesLongerBlendsSwitch)
        XCTAssertFalse(AutoMixStyle.long.usesLongerBlendsSwitch)
    }

    // Quick: short changes, ways out on; keys, voice trading and long blends off.
    func testQuickIsShortWithWaysOut() {
        XCTAssertEqual(AutoMixStyle.quick.title, "Quick")
        XCTAssertEqual(AutoMixStyle.quick.summary, "Short changes, with quick cuts when songs don't match.")
        var expected = AutoMixOptions()
        expected.waysOut = true
        XCTAssertEqual(AutoMixStyle.quick.options(longerBlends: false), expected)
        // The "Longer blends" switch makes no difference.
        XCTAssertEqual(AutoMixStyle.quick.options(longerBlends: true), expected)
        XCTAssertEqual(name(.quick, long: false), "v7p10_44100_11_nokey_200110_free_auto")
        XCTAssertEqual(name(.quick, long: true), "v7p10_44100_11_nokey_200110_free_auto")
    }

    // Long: long blends, key matching and voice trading on; no ways out.
    func testLongIsLongAndKeyMatched() {
        XCTAssertEqual(AutoMixStyle.long.title, "Long")
        XCTAssertEqual(AutoMixStyle.long.summary, "Long, key-matched blends.")
        var expected = AutoMixOptions()
        expected.longBlends = true
        expected.keyShift = true
        expected.autoTrade = true
        XCTAssertEqual(AutoMixStyle.long.options(longerBlends: false), expected)
        XCTAssertEqual(AutoMixStyle.long.options(longerBlends: true), expected)
        XCTAssertEqual(name(.long, long: false), "v7p10_44100_11_nokey_211011_free_auto")
        XCTAssertEqual(name(.long, long: true), "v7p10_44100_11_nokey_211011_free_auto")
    }

    func testPickerListsAllFiveStyles() {
        XCTAssertEqual(AutoMixStyle.allCases.map { $0.title }, ["Smooth", "DJ", "Natural", "Quick", "Long"])
        XCTAssertTrue(SettingsIndex.search("quick").contains(where: { $0.id == "sound.style" }))
    }

    // "Next mix style": the one-off style wins for one blend; Default uses the Settings style.
    @MainActor
    func testNextMixStyleOverridesOnlyWhenSet() {
        let defaults = UserDefaults(suiteName: "automix.nextstyle.tests")!
        defaults.removePersistentDomain(forName: "automix.nextstyle.tests")
        let model = AutoMixModel(maker: FakeBlendMaker(), isFake: false, defaults: defaults)
        model.style = .natural
        XCTAssertNil(model.nextMixStyle)
        XCTAssertEqual(model.options(oneOff: nil), AutoMixStyle.natural.options(longerBlends: false))
        XCTAssertEqual(model.options(oneOff: .long), AutoMixStyle.long.options(longerBlends: false))
        // It is never saved: a fresh model starts at Default.
        model.nextMixStyle = .quick
        let fresh = AutoMixModel(maker: FakeBlendMaker(), isFake: false, defaults: defaults)
        XCTAssertNil(fresh.nextMixStyle)
    }

    func testSavedAndSearchable() {
        XCTAssertTrue(SettingsIndex.search("dj").contains(where: { $0.id == "sound.style" }))
    }

    @MainActor
    func testStyleIsSavedAndDefaultsToSmooth() {
        let defaults = UserDefaults(suiteName: "automix.style.tests")!
        defaults.removePersistentDomain(forName: "automix.style.tests")
        let first = AutoMixModel(maker: FakeBlendMaker(), isFake: false, defaults: defaults)
        XCTAssertEqual(first.style, .smooth)
        first.style = .dj
        let second = AutoMixModel(maker: FakeBlendMaker(), isFake: false, defaults: defaults)
        XCTAssertEqual(second.style, .dj)
        XCTAssertTrue(second.options.longBlends)
    }
}
