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

    // Expected numbers worked out with a small Python port of the maths, not guessed.
    func testStep() {
        var s = EdgeState()
        let loud = [Float](repeating: 1, count: 8)
        s.step(bands: loud, playing: true, dt: 0.1, intensity: 1)
        // The auto-level average moves 0.4 -> 0.4148 and turns the picture down to x0.96429; the bounce spring then rises.
        XCTAssertEqual(s.average, 0.41481405, accuracy: tol)
        for i in 0..<EdgeMath.columns {
            XCTAssertEqual(s.raw[i], 0.56780227, accuracy: 1e-4, "raw \(i)")
            XCTAssertEqual(s.columns[i], 0.56780227, accuracy: 1e-4, "column \(i)")
        }
        XCTAssertEqual(s.breath, 0.5506710, accuracy: tol)
        XCTAssertEqual(s.phase, 0.07079362, accuracy: tol)
        XCTAssertFalse(s.atRest)

        // Paused: it eases down by e^(-5 x 0.1) with no spring.
        s.step(bands: loud, playing: false, dt: 0.1, intensity: 1)
        for i in 0..<EdgeMath.columns { XCTAssertEqual(s.raw[i], 0.34438949, accuracy: 1e-4, "paused column \(i)") }
    }

    func testEachMotionStepsDifferently() {
        let loud = [Float](repeating: 1, count: 8)
        var calm = EdgeState(), punchy = EdgeState()
        calm.step(bands: loud, playing: true, dt: 0.1, intensity: 1, motion: .calm)
        punchy.step(bands: loud, playing: true, dt: 0.1, intensity: 1, motion: .punchy)
        XCTAssertEqual(calm.raw[0], 0.11754798, accuracy: 1e-4)
        XCTAssertEqual(punchy.raw[0], 0.95357522, accuracy: 1e-4)
    }

    func testStopsAtFlat() {
        var s = EdgeState()
        let loud = [Float](repeating: 1, count: 8)
        for _ in 0..<20 { s.step(bands: loud, playing: true, dt: 0.05, intensity: 1) }
        XCTAssertFalse(s.atRest)
        for _ in 0..<200 { s.step(bands: loud, playing: false, dt: 0.05, intensity: 1) }
        XCTAssertTrue(s.atRest)
        XCTAssertEqual(s.columns[3], 0, accuracy: 0.002)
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
        XCTAssertEqual(s.motion, .smoothBounce)
        XCTAssertEqual(s.colour, .cover)
        XCTAssertEqual(EdgeVizStyle.allCases.map { $0.displayName },
                       ["Off", "Milk line", "Mist", "Pearls", "Silk", "Breath", "Frost peaks", "Shuffle"])
    }

    func testSettingsRoundTripAndClean() throws {
        let s = EdgeVizSettings(style: .silk, intensity: 1.37, motion: .punchy, colour: .twoTone)
        let back = try JSONDecoder().decode(EdgeVizSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.cleaned.intensity, 1.35, accuracy: 1e-9)
        XCTAssertEqual(EdgeVizSettings(style: .off, intensity: 7).cleaned.intensity, 2)
        XCTAssertEqual(EdgeVizSettings(style: .off, intensity: -1).cleaned.intensity, 0)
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

    // MARK: liquid bar: ceiling, auto-level, motion, shape, colour

    func testSoftCeilingNeverPassesTheHeadroom() {
        let cases: [(Float, Float)] = [(0, 0), (18, 18), (36, 30.702536), (100, 35.937789), (1000, 36)]
        for (input, expected) in cases {
            let out = EdgeSoftCeiling.apply(input, headroom: 36)
            XCTAssertEqual(out, expected, accuracy: 1e-3, "input \(input)")
            XCTAssertLessThanOrEqual(out, 36)
        }
        XCTAssertEqual(EdgeSoftCeiling.apply(-5, headroom: 36), 0)
        XCTAssertEqual(EdgeSoftCeiling.apply(10, headroom: 0), 0)
    }

    func testSoftCeilingOnlyBendsAboveTheKnee() {
        // 60% of 36 = 21.6: below it nothing changes, at it the curve is continuous.
        XCTAssertEqual(EdgeSoftCeiling.apply(21.6, headroom: 36), 21.6, accuracy: 1e-4)
        XCTAssertLessThan(EdgeSoftCeiling.apply(30, headroom: 36), 30)
        XCTAssertGreaterThan(EdgeSoftCeiling.apply(30, headroom: 36), 21.6)
    }

    func testAutoLevelGain() {
        let cases: [(Float, Float)] = [(0.4, 1.0), (0.8, 0.55), (0.25, 1.5), (0.5, 0.8), (0, 1.5)]
        for (average, gain) in cases {
            XCTAssertEqual(EdgeAutoLevel.gain(average: average), gain, accuracy: 1e-5, "average \(average)")
        }
    }

    func testAutoLevelAverageMovesSlowly() {
        XCTAssertEqual(EdgeAutoLevel.step(average: 0.4, loudness: 1, dt: 0.1), 0.41481405, accuracy: tol)
        XCTAssertEqual(EdgeAutoLevel.step(average: 0.4, loudness: 1, dt: 0), 0.4, accuracy: tol)
    }

    func testBounceOvershootsALittleThenSettles() {
        let first = EdgeMotionMath.step(position: 0, velocity: 0, target: 1, dt: 0.1, motion: .smoothBounce)
        XCTAssertEqual(first.position, 0.58883090, accuracy: tol)
        XCTAssertEqual(first.velocity, 7.47618368, accuracy: 1e-3)
        // Three small steps in (0.3 s) it has swung just past the target and is coming back.
        var top = (position: Float(0), velocity: Float(0))
        for _ in 0..<3 {
            top = EdgeMotionMath.step(position: top.position, velocity: top.velocity, target: 1, dt: 0.1, motion: .smoothBounce)
        }
        XCTAssertEqual(top.position, 1.10071491, accuracy: 1e-3)
        XCTAssertEqual(top.velocity, -0.87417125, accuracy: 1e-2)
        // Coming down fast from above the target.
        let down = EdgeMotionMath.step(position: 1, velocity: 2, target: 0.5, dt: 0.05, motion: .smoothBounce)
        XCTAssertEqual(down.position, 0.95789585, accuracy: 1e-4)
        XCTAssertEqual(down.velocity, -2.92343482, accuracy: 1e-3)
    }

    func testCalmNeverOvershoots() {
        let a = EdgeMotionMath.step(position: 0, velocity: 0, target: 1, dt: 0.1, motion: .calm)
        XCTAssertEqual(a.position, 0.12190138, accuracy: tol)
        XCTAssertEqual(a.velocity, 1.97572189, accuracy: 1e-3)
        var b = (position: Float(0), velocity: Float(0))
        for _ in 0..<5 {
            b = EdgeMotionMath.step(position: b.position, velocity: b.velocity, target: 1, dt: 0.1, motion: .calm)
        }
        XCTAssertEqual(b.position, 0.80085173, accuracy: 1e-4)
        XCTAssertLessThan(b.position, 1)
        XCTAssertEqual(EdgeMotionMath.shapeTarget(1, mean: 0.5, motion: .calm), 0.7, accuracy: tol)
        XCTAssertEqual(EdgeMotionMath.shapeTarget(1, mean: 0.5, motion: .smoothBounce), 1, accuracy: tol)
    }

    func testPunchySnapsToEveryHit() {
        let up = EdgeMotionMath.step(position: 0, velocity: 0, target: 1, dt: 0.1, motion: .punchy)
        XCTAssertEqual(up.position, 0.98889100, accuracy: tol)
        XCTAssertEqual(up.velocity, 0)
        let down = EdgeMotionMath.step(position: 1, velocity: 0, target: 0, dt: 0.05, motion: .punchy)
        XCTAssertEqual(down.position, 0.54881164, accuracy: tol)
    }

    func testMotionNeverGoesBelowFlat() {
        let s = EdgeMotionMath.step(position: 0.01, velocity: -5, target: 0, dt: 0.1, motion: .smoothBounce)
        XCTAssertGreaterThanOrEqual(s.position, 0)
    }

    func testBigStepsStayStable() {
        // A long pause between frames (dt is clamped to 0.1) never blows the spring up.
        var p: Float = 0, v: Float = 0
        for _ in 0..<50 {
            let n = EdgeMotionMath.step(position: p, velocity: v, target: 1, dt: 5, motion: .smoothBounce)
            p = n.position; v = n.velocity
        }
        XCTAssertLessThan(p, 1.2)
        XCTAssertGreaterThan(p, 0.5)
    }

    func testBarOutlineFollowsTheCorner() {
        XCTAssertEqual(EdgeLiquid.baseline(x: 0, width: 300, radius: 26), 26, accuracy: tol)
        XCTAssertEqual(EdgeLiquid.baseline(x: 13, width: 300, radius: 26), 3.4833395, accuracy: tol)
        XCTAssertEqual(EdgeLiquid.baseline(x: 26, width: 300, radius: 26), 0, accuracy: tol)
        XCTAssertEqual(EdgeLiquid.baseline(x: 150, width: 300, radius: 26), 0, accuracy: tol)
        XCTAssertEqual(EdgeLiquid.baseline(x: 287, width: 300, radius: 26), 3.4833395, accuracy: tol)
        XCTAssertEqual(EdgeLiquid.baseline(x: 300, width: 300, radius: 26), 26, accuracy: tol)
        XCTAssertEqual(EdgeLiquid.baseline(x: 0, width: 300, radius: 0), 0)
    }

    func testColourNamesAndOldSettingsMove() throws {
        XCTAssertEqual(EdgeVizMotion.allCases.map { $0.displayName }, ["Calm", "Smooth bounce", "Punchy", "Liquid", "Flow", "Snappy", "Elastic"])
        XCTAssertEqual(EdgeVizColour.allCases.map { $0.displayName }, ["Cover colour", "Milky white", "Two-tone", "Rainbow", "Neon", "Heat", "Silver"])
        let old = Data(#"{"style":"silk","intensity":1.5,"tint":false}"#.utf8)
        let s = try JSONDecoder().decode(EdgeVizSettings.self, from: old)
        XCTAssertEqual(s.style, .silk)
        XCTAssertEqual(s.colour, .milk)
        XCTAssertEqual(s.motion, .smoothBounce)
        let oldTint = Data(#"{"style":"mist","intensity":1,"tint":true}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(EdgeVizSettings.self, from: oldTint).colour, .cover)
    }

    func testNeighbourShade() {
        // Red moves 0.07 round the wheel: hue 0.07 at full saturation and brightness is (1, 0.42, 0).
        let n = EdgePalette.neighbour(of: RGBColor(r: 1, g: 0, b: 0))
        XCTAssertEqual(n.r, 1, accuracy: 1e-9)
        XCTAssertEqual(n.g, 0.42, accuracy: 1e-9)
        XCTAssertEqual(n.b, 0, accuracy: 1e-9)
    }

    func testPalettePerColourSetting() {
        let cover = RGBColor(r: 1, g: 0, b: 0)
        XCTAssertEqual(EdgePalette.make(.milk, cover: cover), .milk)
        XCTAssertEqual(EdgePalette.make(.cover, cover: nil), .milk)
        let c = EdgePalette.make(.cover, cover: cover)
        XCTAssertEqual(c.left, c.right)
        XCTAssertEqual(c.strength, 1)
        XCTAssertEqual(c.left.g, 0.25, accuracy: 1e-9)      // 25% of the way to white
        let two = EdgePalette.make(.twoTone, cover: cover)
        XCTAssertEqual(two.left, c.left)
        XCTAssertNotEqual(two.left, two.right)
        XCTAssertEqual(two.right.g, 0.42 + 0.58 * 0.25, accuracy: 1e-9)
    }

    func testColourFadesBetweenSongs() {
        var fade = EdgeColourFade(.milk)
        XCTAssertTrue(fade.isDone)
        let red = EdgePalette.make(.cover, cover: RGBColor(r: 1, g: 0, b: 0))
        fade.setTarget(red)
        XCTAssertFalse(fade.isDone)
        XCTAssertEqual(fade.current, .milk)
        fade.advance(by: 0.75)      // halfway: smoothstep(0.5) = 0.5
        XCTAssertEqual(fade.current.strength, 0.5, accuracy: 1e-9)
        XCTAssertEqual(fade.current.left.g, (1 + 0.25) / 2, accuracy: 1e-9)
        fade.advance(by: 5)
        XCTAssertTrue(fade.isDone)
        XCTAssertEqual(fade.current, red)
        fade.setTarget(red)         // same colour again: nothing starts
        XCTAssertTrue(fade.isDone)
    }

    func testDemoLevels() {
        let a = EdgeDemoLevels.bands(at: 0)
        XCTAssertEqual(a[0], 0.25, accuracy: tol)
        XCTAssertEqual(a[1], 0.35097652, accuracy: tol)
        let b = EdgeDemoLevels.bands(at: 0.125)
        XCTAssertEqual(b[0], 0.76941429, accuracy: tol)
        XCTAssertEqual(b[7], 0.58962591, accuracy: tol)
        for t in stride(from: 0.0, to: 5.0, by: 0.37) {
            for v in EdgeDemoLevels.bands(at: t) { XCTAssertTrue(v >= 0 && v <= 1) }
        }
    }
}
