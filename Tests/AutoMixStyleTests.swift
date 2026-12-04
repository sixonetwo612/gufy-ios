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
