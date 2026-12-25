import XCTest
@testable import GufyPlayer

// The equalizer's maths, presets and saved settings (no audio hardware involved).
final class EqualizerTests: XCTestCase {
    private func assertCoefficients(_ c: BiquadCoefficients, _ expected: [Double], file: StaticString = #filePath, line: UInt = #line) {
        let got = [c.b0, c.b1, c.b2, c.a1, c.a2]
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

    func testPreampScalesAndOutputNeverPassesFullScale() {
        let out = EQMath.filtered([0.5, -0.5, 0.9], filters: [], preampDB: 12, sampleRate: 44100)
        // +12 dB is about x3.98, so 0.5 would be 1.99: the limiter holds it at -1 dBFS.
        XCTAssertEqual(out[0], 0.891251, accuracy: 1e-4)
        XCTAssertEqual(out[1], -0.891251, accuracy: 1e-4)
        for v in out { XCTAssertLessThanOrEqual(abs(v), 0.891251 + 1e-4) }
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

    func testPreampStaysInRange() {
        XCTAssertEqual(EQSettings.snappedPreamp(3), 3)
        XCTAssertEqual(EQSettings.snappedPreamp(40), 12)
        XCTAssertEqual(EQSettings.snappedPreamp(-3.2), -3)
        XCTAssertEqual(EQSettings.snappedPreamp(-40), -12)
    }

    // MARK: headroom, curve and limiter

    private func bandFilters(_ gains: [Double]) -> [EQFilter] {
        return EQSettings(enabled: true, preset: "Custom", gains: gains, preamp: 0, headphone: nil).bandFilters
    }

    private func presetFilters(_ name: String) -> [EQFilter] {
        return bandFilters(EQPresets.named(name)!.gains)
    }

    func testCurvePeakOfThePresets() {
        XCTAssertEqual(EQMath.curvePeakDB(filters: presetFilters("Flat")), 0.0, accuracy: 0.02)
        XCTAssertEqual(EQMath.curvePeakDB(filters: presetFilters("Bass boost")), 7.15, accuracy: 0.02)
        XCTAssertEqual(EQMath.curvePeakDB(filters: presetFilters("Treble boost")), 6.41, accuracy: 0.02)
        XCTAssertEqual(EQMath.curvePeakDB(filters: presetFilters("Vocal")), 5.41, accuracy: 0.02)
        XCTAssertEqual(EQMath.curvePeakDB(filters: presetFilters("V shape")), 5.85, accuracy: 0.02)
        XCTAssertEqual(EQMath.curvePeakDB(filters: bandFilters([Double](repeating: 12, count: 10))), 18.5, accuracy: 0.02)
        XCTAssertEqual(EQMath.curvePeakDB(filters: presetFilters("Treble boost"), sampleRate: 44100), 6.31, accuracy: 0.02)
    }

    func testCurvePeakOfOneBand() {
        let boost = EQFilter(kind: .peak, frequency: 1000, q: 1.4, gain: 6)
        let cut = EQFilter(kind: .peak, frequency: 1000, q: 1.4, gain: -6)
        XCTAssertEqual(EQMath.curvePeakDB(filters: [boost]), 6.0, accuracy: 0.005)
        XCTAssertEqual(EQMath.curvePeakDB(filters: [cut]), 0.0, accuracy: 0.005)
    }

    func testMagnitudeOfFilters() {
        let peak = EQMath.coefficients(kind: .peak, frequency: 1000, gainDB: 6, q: 1.4, sampleRate: 48000)
        XCTAssertEqual(EQMath.magnitudeDB(peak, frequency: 1000, sampleRate: 48000), 6.0, accuracy: 0.001)
        XCTAssertEqual(EQMath.magnitudeDB(peak, frequency: 100, sampleRate: 48000), 0.0335, accuracy: 0.001)
        let low = EQMath.coefficients(kind: .lowShelf, frequency: 100, gainDB: 6, q: 0.7, sampleRate: 48000)
        XCTAssertEqual(EQMath.magnitudeDB(low, frequency: 20, sampleRate: 48000), 5.9847, accuracy: 0.001)
        XCTAssertEqual(EQMath.magnitudeDB(low, frequency: 10000, sampleRate: 48000), 0.0, accuracy: 0.001)
        let high = EQMath.coefficients(kind: .highShelf, frequency: 8000, gainDB: -4, q: 0.7, sampleRate: 48000)
        XCTAssertEqual(EQMath.magnitudeDB(high, frequency: 20000, sampleRate: 48000), -3.9957, accuracy: 0.001)
        XCTAssertEqual(EQMath.magnitudeDB(high, frequency: 100, sampleRate: 48000), 0.0, accuracy: 0.001)
    }

    func testSafePreamp() {
        XCTAssertEqual(EQMath.safePreampDB(filters: presetFilters("Bass boost"), preampDB: 0), -7.15, accuracy: 0.02)
        XCTAssertEqual(EQMath.safePreampDB(filters: presetFilters("Bass boost"), preampDB: -10), -10, accuracy: 1e-9)
        XCTAssertEqual(EQMath.safePreampDB(filters: presetFilters("Bass boost"), preampDB: 6), -1.15, accuracy: 0.02)
        XCTAssertEqual(EQMath.safePreampDB(filters: presetFilters("Flat"), preampDB: 3), 3, accuracy: 1e-9)
        XCTAssertEqual(EQMath.safePreampDB(filters: presetFilters("Flat"), preampDB: 12), 12, accuracy: 1e-9)
        // A headphone profile already carries a safe preamp, which stays as it is.
        let autoEQ = [EQFilter(kind: .peak, frequency: 1000, q: 1.4, gain: 6)]
        XCTAssertEqual(EQMath.safePreampDB(filters: autoEQ, preampDB: -6.5), -6.5, accuracy: 1e-9)
    }

    func testSoftLimit() {
        let cases: [(Float, Float)] = [(0.5, 0.5), (0.891251, 0.891251), (0.95, 0.944882), (1.0, 0.974074),
                                       (1.5, 0.999997), (4.0, 1.0), (-1.2, -0.999259)]
        for (input, expected) in cases {
            XCTAssertEqual(EQMath.softLimit(input), expected, accuracy: 1e-5)
        }
        XCTAssertLessThanOrEqual(abs(EQMath.softLimit(100)), 1)
    }

    func testLimiterLeavesQuietAudioAlone() {
        var limiter = EQLimiter(sampleRate: 48000)
        let out = limiter.process([[Float](repeating: 0.5, count: 100), [Float](repeating: 0.5, count: 100)])
        for c in 0..<2 { for v in out[c] { XCTAssertEqual(v, 0.5, accuracy: 1e-4) } }
    }

    func testLimiterIsLinkedAcrossChannels() {
        var limiter = EQLimiter(sampleRate: 48000)
        let out = limiter.process([[Float](repeating: 2.0, count: 100), [Float](repeating: 0.5, count: 100)])
        for v in out[0] { XCTAssertEqual(v, 0.891251, accuracy: 1e-4) }
        for v in out[1] { XCTAssertEqual(v, 0.2228128, accuracy: 1e-4) }
    }

    func testLimiterReleasesAfterALoudPart() {
        var limiter = EQLimiter(sampleRate: 48000)
        let loud = limiter.process([[Float](repeating: 2.0, count: 100)])[0]
        let quiet = limiter.process([[Float](repeating: 0.1, count: 48000)])[0]
        for v in loud + quiet { XCTAssertLessThanOrEqual(abs(v), 0.891251 + 1e-6) }
        XCTAssertEqual(quiet.last ?? 0, 0.1, accuracy: 1e-3)
    }

    func testLimiterWorksOnOneChannel() {
        var limiter = EQLimiter(sampleRate: 48000)
        let out = limiter.process([[2.0, -2.0, 0.5, 0.5]])[0]
        XCTAssertEqual(out[0], 0.891251, accuracy: 1e-4)
        XCTAssertEqual(out[1], -0.891251, accuracy: 1e-4)
        XCTAssertEqual(out[2], 0.5 * 0.891251 / 2, accuracy: 1e-3)
    }

    func testBoostedLoudSineDoesNotClip() {
        let rate = 48000.0
        let input: [Float] = (0..<48000).map { Float(sin(2 * Double.pi * 50 * Double($0) / rate)) }
        let filters = presetFilters("Bass boost")
        let preamp = EQMath.safePreampDB(filters: filters, preampDB: 0)
        let out = EQMath.filtered(input, filters: filters, preampDB: preamp, sampleRate: rate)
        XCTAssertLessThanOrEqual(out.map { abs($0) }.max() ?? 0, 1.0)
        let lastHalf = out[24000...].map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(lastHalf, 0.85)
        XCTAssertLessThanOrEqual(lastHalf, 1.0)
    }

    private func sine(_ count: Int, from start: Int, amplitude: Double = 0.2) -> [Float] {
        return (start..<(start + count)).map { Float(amplitude * sin(2 * Double.pi * 1000 * Double($0) / 48000)) }
    }

    private func largestJump(_ x: ArraySlice<Float>) -> Float {
        var best: Float = 0
        var previous = x.first ?? 0
        for v in x.dropFirst() {
            best = max(best, abs(v - previous))
            previous = v
        }
        return best
    }

    func testChangingAnotherBandDoesNotPop() {
        var gains = [Double](repeating: 0, count: 10)
        gains[5] = 6
        var stream = EQStream(sampleRate: 48000)
        stream.snap(filters: bandFilters(gains), preampDB: 0)
        let before = stream.process(sine(4800, from: 0))
        // Band 0 goes from 0 to +0.5 dB: the 1 kHz filter in slot 5 must keep its memory.
        gains[0] = 0.5
        stream.retarget(filters: bandFilters(gains), preampDB: 0)
        let after = stream.process(sine(4096, from: 4800))
        let jumpBefore = largestJump(before[(4800 - 2048)...])
        let jumpAfter = largestJump(after[..<2048])
        XCTAssertGreaterThan(jumpBefore, 0.01)
        XCTAssertLessThanOrEqual(jumpAfter, jumpBefore * 1.5)
    }

    func testBigGainChangeFadesInWithoutSpikes() {
        var stream = EQStream(sampleRate: 48000)
        stream.snap(filters: bandFilters([Double](repeating: 0, count: 10)), preampDB: 0)
        _ = stream.process(sine(4800, from: 0))
        var gains = [Double](repeating: 0, count: 10)
        gains[5] = 12
        stream.retarget(filters: bandFilters(gains), preampDB: 0)
        let out = stream.process(sine(4096, from: 4800))
        // Steady level: +12 dB is about x3.98 of 0.2.
        let expected: Float = 0.2 * 3.981
        let settled = out[1536..<(1536 + 48)].map { abs($0) }.max() ?? 0
        XCTAssertEqual(settled, expected, accuracy: expected * 0.03)
        let steadyJump = largestJump(out[3000...])
        XCTAssertLessThanOrEqual(largestJump(out[...]), steadyJump * 1.5)
    }

    // The models below write to the app's one shared equalizer: leave it flat for the tests that follow.
    override func tearDown() {
        EQShared.shared.publish(filters: [], preampDB: 0)
        super.tearDown()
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
    func testPreampCanBoostAndIsClampedToTwelve() {
        let (model, _) = freshModel()
        model.setPreamp(db: 5)
        XCTAssertEqual(model.settings.preamp, 5)
        model.setPreamp(db: 40)
        XCTAssertEqual(model.settings.preamp, 12)
        model.setPreamp(db: -4)
        XCTAssertEqual(model.settings.preamp, -4)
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
