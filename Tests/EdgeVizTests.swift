import XCTest
@testable import GufyPlayer

// The mini player edge visualizer's maths: the desktop player's Rust tests ported with the same
// values, plus the 8-band meter, the cross-blend and Shuffle. Expected meter values were worked
// out with a small float32 Python port of visualizer.rs, not guessed.
final class EdgeVizTests: XCTestCase {
    private let tol: Float = 1e-5

    private func sine(_ frequency: Double, amplitude: Double, rate: Double, count: Int = 1024) -> [Float] {
        (0..<count).map { Float(amplitude * sin(2 * Double.pi * frequency * Double($0) / rate)) }
    }

    // MARK: edge_viz_math.rs

    func testSpreadBands() {
        let bands: [Float] = [0, 1, 0, 1, 0, 1, 0, 1]
        let result = EdgeMath.spreadBands(bands, columns: 15)
        let expected: [Float] = [0, 0.5, 1, 0.5, 0, 0.5, 1, 0.5, 0, 0.5, 1, 0.5, 0, 0.5, 1]
        XCTAssertEqual(result.count, 15)
        for i in 0..<15 { XCTAssertEqual(result[i], expected[i], accuracy: tol, "index \(i)") }

        XCTAssertEqual(EdgeMath.spreadBands([Float](repeating: 0, count: 8), columns: 0).count, 0)
        XCTAssertEqual(EdgeMath.spreadBands([0.3, 0, 0, 0, 0, 0, 0, 0.9], columns: 1), [0.3])

        let result2 = EdgeMath.spreadBands([0.3, 0, 0, 0, 0, 0, 0, 0.9], columns: 24)
        XCTAssertEqual(result2[0], 0.3, accuracy: tol)
        XCTAssertEqual(result2[23], 0.9, accuracy: tol)
    }

    func testFollow() {
        XCTAssertEqual(EdgeMath.follow(0, 1, dt: 0, attack: 10, release: 2), 0.0, accuracy: tol)
        XCTAssertEqual(EdgeMath.follow(0, 1, dt: 0.1, attack: 10, release: 2), 0.6321206, accuracy: tol)
        XCTAssertEqual(EdgeMath.follow(1, 0, dt: 0.1, attack: 10, release: 2), 0.8187308, accuracy: tol)
        XCTAssertEqual(EdgeMath.follow(0, 1, dt: 5.0, attack: 10, release: 2), 0.6321206, accuracy: tol)
    }

    func testLoudness() {
        XCTAssertEqual(EdgeMath.loudness([Float](repeating: 0.5, count: 8)), 0.5, accuracy: tol)
        XCTAssertEqual(EdgeMath.loudness([1, 0, 0, 0, 0, 0, 0, 0]), 0.35355339, accuracy: tol)
        XCTAssertEqual(EdgeMath.loudness([Float](repeating: 3, count: 8)), 1.0, accuracy: tol)
    }

    func testShape() {
        XCTAssertEqual(EdgeMath.shape(0.5, intensity: 1), 0.5946036, accuracy: tol)
        XCTAssertEqual(EdgeMath.shape(1, intensity: 1), 1.0, accuracy: tol)
        XCTAssertEqual(EdgeMath.shape(0.25, intensity: 2), 0.5946036, accuracy: tol)
        XCTAssertEqual(EdgeMath.shape(0.8, intensity: 2), 1.0, accuracy: tol)
        XCTAssertEqual(EdgeMath.shape(-1, intensity: 1), 0.0, accuracy: tol)
        XCTAssertEqual(EdgeMath.shape(0.5, intensity: 0), 0.0, accuracy: tol)
    }

    func testStep() {
        var s = EdgeState()
        let loud = [Float](repeating: 1, count: 8)
        s.step(bands: loud, playing: true, dt: 0.1, intensity: 1)
        for i in 0..<EdgeMath.columns { XCTAssertEqual(s.columns[i], 0.8347011, accuracy: tol, "column \(i)") }
        XCTAssertEqual(s.breath, 0.5506710, accuracy: tol)
        XCTAssertEqual(s.phase, 0.07079362, accuracy: tol)
        XCTAssertFalse(s.atRest)

        s.step(bands: loud, playing: false, dt: 0.1, intensity: 1)
        for i in 0..<EdgeMath.columns { XCTAssertEqual(s.columns[i], 0.4580928, accuracy: tol, "paused column \(i)") }
    }

    func testAtRest() {
        XCTAssertTrue(EdgeState().atRest)
        XCTAssertFalse(EdgeState.still.atRest)
    }

    func testPhaseStaysBelowOne() {
        var s = EdgeState()
        for _ in 0..<500 { s.step(bands: [Float](repeating: 1, count: 8), playing: true, dt: 0.1, intensity: 1) }
        XCTAssertGreaterThanOrEqual(s.phase, 0)
        XCTAssertLessThan(s.phase, 1)
    }

    // MARK: visualizer.rs (the 8-band meter)

    func testToneLightsUpItsOwnBand() {
        let levels = BandMeter.levels(of: sine(800, amplitude: 0.5, rate: 44100), sampleRate: 44100)
        XCTAssertEqual(levels.firstIndex(of: levels.max()!), 3)
        XCTAssertGreaterThan(levels[3], 0.6)
        XCTAssertLessThan(levels[0], 0.2)
        XCTAssertLessThan(levels[7], 0.2)
    }

    func testSilenceHasNoLevel() {
        XCTAssertEqual(BandMeter.levels(of: [Float](repeating: 0, count: 1024), sampleRate: 44100),
                       [Float](repeating: 0, count: 8))
    }

    func testQuietSinesGiveTheComputedLevels() {
        // Values from the Python port of visualizer.rs (float32).
        func check(_ f: Double, _ a: Double, _ rate: Double, band: Int, _ expected: Float) {
            let levels = BandMeter.levels(of: sine(f, amplitude: a, rate: rate), sampleRate: Float(rate))
            XCTAssertEqual(levels[band], expected, accuracy: 0.003, "\(f) Hz")
            for other in 0..<8 where other != band { XCTAssertLessThan(levels[other], 0.05, "\(f) Hz, band \(other)") }
        }
        check(800, 0.01, 44100, band: 3, 0.53392)
        check(1800, 0.002, 48000, band: 4, 0.2731)
        check(150, 0.02, 44100, band: 1, 0.55711)
        check(14000, 0.01, 44100, band: 7, 0.76119)
        check(60, 0.05, 44100, band: 0, 0.67947)
    }

    func testLoudSinesReachFullLevel() {
        XCTAssertEqual(BandMeter.levels(of: sine(60, amplitude: 0.5, rate: 44100), sampleRate: 44100)[0], 1, accuracy: 0.001)
        XCTAssertEqual(BandMeter.levels(of: sine(4000, amplitude: 0.5, rate: 48000), sampleRate: 48000)[5], 1, accuracy: 0.001)
    }

    func testHighBandIsCappedBelowHalfTheSampleRate() {
        // At 22.05 kHz the 14 kHz band is held at 0.45 x the rate (9.9 kHz); a 8 kHz tone still shows in band 6.
        let levels = BandMeter.levels(of: sine(8000, amplitude: 0.5, rate: 22050), sampleRate: 22050)
        XCTAssertEqual(levels[6], 1, accuracy: 0.001)
    }

    // Audio arrives in odd-sized stereo blocks; the meter must still give the same levels as one mono run.
    func testFeedingInBlocksGivesTheSameLevels() {
        let mono = sine(800, amplitude: 0.01, rate: 44100, count: 2048)
        var meter = BandMeter(sampleRate: 44100)
        defer { meter.deallocate() }
        let out = UnsafeMutablePointer<Float>.allocate(capacity: 8)
        out.initialize(repeating: 0, count: 8)
        defer { out.deallocate() }
        let left = UnsafeMutablePointer<Float>.allocate(capacity: 300)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: 300)
        defer { left.deallocate(); right.deallocate() }
        let pair = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: 2)
        pair[0] = left
        pair[1] = right
        defer { pair.deallocate() }
        var windows = 0
        var at = 0
        while at < mono.count {
            let n = min(300, mono.count - at)
            for i in 0..<n { left[i] = mono[at + i]; right[i] = mono[at + i] }
            if meter.feed(channels: UnsafePointer(pair), channelCount: 2, frames: n, levels: out) { windows += 1 }
            at += n
        }
        XCTAssertEqual(windows, 2)
        XCTAssertEqual(out[3], 0.53392, accuracy: 0.003)
    }

    func testLevelsPackingKeepsEachBandWithinOneByte() {
        let levels: [Float] = [0, 0.25, 0.5, 0.75, 1, 0.1, 0.9, 0.333]
        let back = levels.withUnsafeBufferPointer { EdgeLevelsPacking.unpack(EdgeLevelsPacking.pack($0.baseAddress!)) }
        for i in 0..<8 { XCTAssertEqual(back[i], levels[i], accuracy: 1.0 / 255) }
    }

    // MARK: settings and names

    func testDefaultsAndNames() {
        let s = EdgeVizSettings()
        XCTAssertEqual(s.style, .off)
        XCTAssertEqual(s.intensity, 1.0)
        XCTAssertTrue(s.tint)
        XCTAssertEqual(EdgeVizStyle.allCases.map { $0.displayName },
                       ["Off", "Milk line", "Mist", "Pearls", "Silk", "Breath", "Frost peaks", "Shuffle"])
    }

    func testSettingsRoundTripAndClean() throws {
        let s = EdgeVizSettings(style: .silk, intensity: 1.37, tint: false)
        let back = try JSONDecoder().decode(EdgeVizSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.cleaned.intensity, 1.35, accuracy: 1e-9)
        XCTAssertEqual(EdgeVizSettings(style: .off, intensity: 7, tint: true).cleaned.intensity, 2)
        XCTAssertEqual(EdgeVizSettings(style: .off, intensity: -1, tint: true).cleaned.intensity, 0)
    }

    // MARK: blend

    func testSmoothstepWeights() {
        XCTAssertEqual(EdgeVizBlend.smoothstep(0), 0, accuracy: tol)
        XCTAssertEqual(EdgeVizBlend.smoothstep(0.25), 0.15625, accuracy: tol)
        XCTAssertEqual(EdgeVizBlend.smoothstep(0.5), 0.5, accuracy: tol)
        XCTAssertEqual(EdgeVizBlend.smoothstep(1), 1, accuracy: tol)
        XCTAssertEqual(EdgeVizBlend.smoothstep(2), 1, accuracy: tol)
    }

    func testBlendRunsOverTwoAndAHalfSeconds() {
        var b = EdgeVizBlend(look: .milkLine)
        XCTAssertFalse(b.isBlending)
        b.setTarget(.mist)
        XCTAssertTrue(b.isBlending)
        XCTAssertEqual(b.from, .milkLine)
        XCTAssertEqual(b.to, .mist)
        XCTAssertEqual(b.weight, 0, accuracy: tol)
        b.advance(by: 0.625)
        XCTAssertEqual(b.weight, 0.15625, accuracy: tol)
        b.advance(by: 0.625)
        XCTAssertEqual(b.weight, 0.5, accuracy: tol)
        b.advance(by: 1.25)
        XCTAssertEqual(b.weight, 1, accuracy: tol)
        XCTAssertFalse(b.isBlending)
        XCTAssertEqual(b.from, .mist)
    }

    func testChangingMindHalfwayStartsFromTheNearerLook() {
        var b = EdgeVizBlend(look: .milkLine)
        b.setTarget(.mist)
        b.advance(by: 2.0)                 // past halfway
        b.setTarget(.pearls)
        XCTAssertEqual(b.from, .mist)
        XCTAssertEqual(b.to, .pearls)
        XCTAssertEqual(b.weight, 0, accuracy: tol)
    }

    func testFinishJumpsToTheEnd() {
        var b = EdgeVizBlend(look: .silk)
        b.setTarget(.breath)
        b.finish()
        XCTAssertFalse(b.isBlending)
        XCTAssertEqual(b.weight, 1, accuracy: tol)
        XCTAssertEqual(b.from, .breath)
    }

    // MARK: shuffle

    func testShuffleOrderNeverRepeatsBackToBack() {
        var s = EdgeVizShuffle()
        XCTAssertEqual(s.current, .milkLine)
        var seen: [EdgeVizStyle] = [s.current]
        for _ in 0..<12 { seen.append(s.next()) }
        let order: [EdgeVizStyle] = [.milkLine, .silk, .pearls, .mist, .frostPeaks, .breath]
        XCTAssertEqual(Array(seen.prefix(7)), order + [.milkLine])
        for i in 1..<seen.count { XCTAssertNotEqual(seen[i], seen[i - 1]) }
    }

    func testShuffleMovesOnEvery45Seconds() {
        var s = EdgeVizShuffle()
        var changes = 0
        for _ in 0..<89 { if s.advance(by: 0.5) != nil { changes += 1 } }   // 44.5 s, exact in floats
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(s.advance(by: 0.5), .silk)
        XCTAssertNil(s.advance(by: 44))
        XCTAssertEqual(s.advance(by: 1), .pearls)
    }

    func testNewSongRestartsTheShuffleClock() {
        var d = EdgeVizDirector()
        d.setStyle(.shuffle)
        XCTAssertEqual(d.blend.to, .milkLine)
        d.advance(by: 40)                  // 40 s in
        d.songChanged()
        XCTAssertEqual(d.blend.to, .silk)
        d.advance(by: 10)                  // would have been 50 s: the clock restarted at the song
        XCTAssertEqual(d.blend.to, .silk)
        d.advance(by: 35)
        XCTAssertEqual(d.blend.to, .pearls)
    }

    func testFixedLookIgnoresSongsAndTime() {
        var d = EdgeVizDirector()
        d.setStyle(.pearls)
        d.songChanged()
        d.advance(by: 100)
        XCTAssertEqual(d.blend.to, .pearls)
        XCTAssertFalse(d.blend.isBlending)
    }

    func testChangingLookBlendsAndTurningOnStartsSettled() {
        var d = EdgeVizDirector()
        d.setStyle(.silk)
        XCTAssertFalse(d.blend.isBlending)
        XCTAssertEqual(d.blend.to, .silk)
        d.setStyle(.breath)
        XCTAssertTrue(d.blend.isBlending)
        XCTAssertEqual(d.blend.from, .silk)
        d.advance(by: 2.5)
        XCTAssertEqual(d.blend.weight, 1, accuracy: tol)
        d.setStyle(.off)
        d.setStyle(.mist)
        XCTAssertFalse(d.blend.isBlending)
        XCTAssertEqual(d.blend.to, .mist)
    }
}
