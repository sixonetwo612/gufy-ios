import XCTest
@testable import GufyPlayer

// The equalizer's maths, presets and saved settings (no audio hardware involved).
final class EqualizerTests: XCTestCase {
    private func assertCoefficients(_ c: BiquadCoefficients, _ expected: [Double], file: StaticString = #filePath, line: UInt = #line) {
        let got = [Double(c.b0), Double(c.b1), Double(c.b2), Double(c.a1), Double(c.a2)]
        for (g, e) in zip(got, expected) {
            XCTAssertEqual(g, e, accuracy: 1e-5, file: file, line: line)
        }
    }

    // Expected numbers come from the cookbook formulas worked in python3 (b0 b1 b2 a1 a2, divided by a0).
    func testPeakCoefficients() {
        let c = EQMath.coefficients(kind: .peak, frequency: 1000, gainDB: 6, q: 1.4, sampleRate: 44100)
        assertCoefficients(c, [1.0344930836003479, -1.9111227194596088, 0.8961923586562969,
                               -1.9111227194596088, 0.9306854422566447])
    }

    func testLowShelfCoefficients() {
        let c = EQMath.coefficients(kind: .lowShelf, frequency: 105, gainDB: 5, q: 0.7, sampleRate: 48000)
        assertCoefficients(c, [1.0028388340669951, -1.9829453646927022, 0.9803563221165152,
                               -1.9830000263991252, 0.9831404944770874])
    }

    func testHighShelfCoefficients() {
        let c = EQMath.coefficients(kind: .highShelf, frequency: 10000, gainDB: -3, q: 0.7, sampleRate: 44100)
        assertCoefficients(c, [0.8291079336087568, -0.05821690837949515, 0.13891472600228663,
                               -0.26989808416626154, 0.1797038353978098])
    }

    func testZeroDecibelPeakPassesSignalThrough() {
        let input: [Float] = (0..<500).map { Float(sin(Double($0) * 0.1)) * 0.5 }
        let out = EQMath.filtered(input, filters: [EQFilter(kind: .peak, frequency: 1000, q: 1.4, gain: 0)], sampleRate: 44100)
        for (a, b) in zip(input, out) { XCTAssertEqual(a, b, accuracy: 1e-6) }
    }

    func testSineThroughPeakIsAboutSixDecibelsLouder() {
        let rate = 44100.0
        let input: [Float] = (0..<20000).map { Float(0.25 * sin(2 * Double.pi * 1000 * Double($0) / rate)) }
        let out = EQMath.filtered(input, filters: [EQFilter(kind: .peak, frequency: 1000, q: 1.4, gain: 6)], sampleRate: rate)
        func rms(_ x: ArraySlice<Float>) -> Double {
            (x.reduce(0.0) { $0 + Double($1 * $1) } / Double(x.count)).squareRoot()
        }
        let change = 20 * log10(rms(out[2000...]) / rms(input[2000...]))
        XCTAssertEqual(change, 6.0, accuracy: 0.3)
    }

    func testPreampScalesAndOutputIsClamped() {
        let out = EQMath.filtered([0.5, -0.5, 0.9], filters: [], preampDB: 12, sampleRate: 44100)
        // +12 dB is about x3.98, so 0.5 becomes about 1.99 and is clamped to 1.
        XCTAssertEqual(out, [1, -1, 1])
        let quiet = EQMath.filtered([0.1], filters: [], preampDB: -6.0206, sampleRate: 44100)
        XCTAssertEqual(quiet[0], 0.05, accuracy: 0.0005)
    }

    func testFilterAboveTheAudioRangeDoesNothing() {
        let c = EQMath.coefficients(kind: .peak, frequency: 16000, gainDB: 6, q: 1.4, sampleRate: 22050)
        XCTAssertEqual(c, .identity)
    }

    func testPresetValues() {
        XCTAssertEqual(EQPresets.all.map(\.name), ["Flat", "Bass boost", "Treble boost", "Vocal", "V shape"])
        XCTAssertEqual(EQPresets.named("Flat")?.gains, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(EQPresets.named("Bass boost")?.gains, [6, 5, 4, 2, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(EQPresets.named("Treble boost")?.gains, [0, 0, 0, 0, 0, 1, 2, 4, 5, 6])
        XCTAssertEqual(EQPresets.named("Vocal")?.gains, [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1])
        XCTAssertEqual(EQPresets.named("V shape")?.gains, [5, 4, 2, 0, -2, -2, 0, 2, 4, 5])
    }

    func testGainSnapsToHalfDecibelsAndStaysInRange() {
        XCTAssertEqual(EQSettings.snapped(2.3), 2.5)
        XCTAssertEqual(EQSettings.snapped(-0.2), 0)
        XCTAssertEqual(EQSettings.snapped(40), 12)
        XCTAssertEqual(EQSettings.snapped(-40), -12)
    }

    @MainActor
    private func freshModel(_ name: String = #function) -> (EqualizerModel, UserDefaults) {
        let defaults = UserDefaults(suiteName: "eq-test-\(name)")!
        defaults.removePersistentDomain(forName: "eq-test-\(name)")
        return (EqualizerModel(defaults: defaults, isFake: true, persists: true), defaults)
    }

    @MainActor
    func testMovingASliderMakesItCustom() {
        let (model, _) = freshModel()
        XCTAssertEqual(model.summary, "Off")
        model.setEnabled(true)
        model.setPreset("Bass boost")
        XCTAssertEqual(model.summary, "Bass boost")
        XCTAssertEqual(model.settings.gains[0], 6)
        model.setGain(band: 3, db: 1)
        XCTAssertEqual(model.settings.preset, "Custom")
        XCTAssertEqual(model.summary, "Custom")
        XCTAssertEqual(model.settings.gains[3], 1)
        model.setEnabled(false)
        XCTAssertEqual(model.summary, "Off")
    }

    @MainActor
    func testSettingsAreSavedAndLoaded() {
        let (model, defaults) = freshModel()
        model.setEnabled(true)
        model.setPreset("Vocal")
        model.setPreamp(db: -3)
        let again = EqualizerModel(defaults: defaults, isFake: true, persists: true)
        XCTAssertEqual(again.settings, model.settings)
        XCTAssertEqual(again.summary, "Vocal")
    }

    @MainActor
    func testHeadphoneReplacesBandsAndBackRestoresThem() throws {
        let (model, _) = freshModel()
        model.setEnabled(true)
        model.setPreset("V shape")
        let profile = try AutoEQ.parseProfile("Preamp: -4.0 dB\nFilter 1: ON PK Fc 1500 Hz Gain -2.5 dB Q 1.20\n")
        model.applyHeadphone(name: "Demo Phones", profile: profile)
        XCTAssertEqual(model.summary, "Demo Phones")
        XCTAssertEqual(model.settings.activeFilters.count, 1)
        XCTAssertEqual(model.settings.activePreamp, -4)
        model.backToMyEQ()
        XCTAssertEqual(model.summary, "V shape")
        XCTAssertEqual(model.settings.activeFilters.count, 10)
        XCTAssertEqual(model.settings.gains, [5, 4, 2, 0, -2, -2, 0, 2, 4, 5])
    }
}
