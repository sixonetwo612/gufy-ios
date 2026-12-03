import XCTest
@testable import GufyPlayer

// The second round of the edge visualizer: the middle layout, kicks and beats, sparks, the voice line,
// the colour wipe and AutoMix sweep, the new motions and colours, height and settings. Expected numbers
// were worked out by hand or with a small Python port, not guessed.
final class EdgeViz2Tests: XCTestCase {
    private let tol: Float = 1e-5

    // MARK: the middle layout

    func testDistanceFromMiddle() {
        XCTAssertEqual(EdgeLayout.distanceFromMiddle(0), 1, accuracy: tol)
        XCTAssertEqual(EdgeLayout.distanceFromMiddle(0.5), 0, accuracy: tol)
        XCTAssertEqual(EdgeLayout.distanceFromMiddle(0.25), 0.5, accuracy: tol)
        XCTAssertEqual(EdgeLayout.distanceFromMiddle(1), 1, accuracy: tol)
        XCTAssertEqual(EdgeLayout.bandPosition(0.25), 3.5, accuracy: tol)
        XCTAssertEqual(EdgeLayout.bandPosition(0.75), 3.5, accuracy: tol)
    }

    func testSpreadMiddleIsMirroredWithBassInTheMiddle() {
        let bands: [Float] = [0, 1, 2, 3, 4, 5, 6, 7]
        let cols = EdgeLayout.spreadMiddle(bands, columns: 24)
        XCTAssertEqual(cols.count, 24)
        XCTAssertEqual(cols[11], 0.2916667, accuracy: 1e-5)
        XCTAssertEqual(cols[12], 0.2916667, accuracy: 1e-5)
        XCTAssertEqual(cols[0], 6.7083333, accuracy: 1e-5)
        XCTAssertEqual(cols[23], 6.7083333, accuracy: 1e-5)
        for i in 0..<12 { XCTAssertEqual(cols[i], cols[23 - i], accuracy: 1e-5) }
        XCTAssertEqual(EdgeLayout.spreadMiddle(bands, columns: 0), [])
    }

    func testInnerColumnAndPulseWeight() {
        XCTAssertEqual(EdgeLayout.innerColumn(of: 0, columns: 24), 1)
        XCTAssertEqual(EdgeLayout.innerColumn(of: 10, columns: 24), 11)
        XCTAssertEqual(EdgeLayout.innerColumn(of: 11, columns: 24), 11)
        XCTAssertEqual(EdgeLayout.innerColumn(of: 12, columns: 24), 12)
        XCTAssertEqual(EdgeLayout.innerColumn(of: 13, columns: 24), 12)
        XCTAssertEqual(EdgeLayout.innerColumn(of: 23, columns: 24), 22)
        XCTAssertEqual(EdgeLayout.pulseWeight(column: 11, columns: 24), 0.9791667, accuracy: 1e-5)
        XCTAssertEqual(EdgeLayout.pulseWeight(column: 0, columns: 24), 0.5208333, accuracy: 1e-5)
    }

    // MARK: kicks

    func testKickDetector() {
        var d = EdgeKickDetector()
        let dt: Float = 1.0 / 60
        // The very first loud level counts as a kick (it jumps up from nothing).
        XCTAssertTrue(d.hear(bass: 0.2, dt: dt))
        for _ in 0..<59 { XCTAssertFalse(d.hear(bass: 0.2, dt: dt)) }
        // A jump to 0.5 is a kick; staying at 0.6 right after is not (too soon, and not a new jump).
        XCTAssertTrue(d.hear(bass: 0.5, dt: dt))
        XCTAssertFalse(d.hear(bass: 0.6, dt: dt))
        // Staying high does not fire again once the wait is over, because the level is not rising.
        for _ in 0..<30 { XCTAssertFalse(d.hear(bass: 0.6, dt: dt)) }
        // Falling and then jumping again is a new kick.
        for _ in 0..<60 { _ = d.hear(bass: 0.2, dt: dt) }
        XCTAssertTrue(d.hear(bass: 0.5, dt: dt))
    }

    func testBassIsTheLouderOfTheTwoLowestBands() {
        XCTAssertEqual(EdgeKickDetector.bass([0.3, 0.7, 0.9, 0, 0, 0, 0, 0]), 0.7)
        XCTAssertEqual(EdgeKickDetector.bass([0.8, 0.1, 0.9, 0, 0, 0, 0, 0]), 0.8)
    }

    // MARK: the beat clock

    func testReactiveClockFiresOnKicks() {
        var c = EdgeBeatClock()
        XCTAssertTrue(c.advance(now: 1.0, kick: true))
        XCTAssertFalse(c.advance(now: 1.05, kick: false))
        XCTAssertFalse(c.advance(now: 1.1, kick: true))     // too soon after the last bounce
        XCTAssertTrue(c.advance(now: 1.2, kick: true))
    }

    func testSteadyTempoFiresOnThePredictedBeat() {
        var c = EdgeBeatClock()
        c.setTempo(bpm: 120, steady: 0.9)
        XCTAssertEqual(c.period ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertTrue(c.advance(now: 10.0, kick: true))         // the first kick starts the beats
        XCTAssertFalse(c.advance(now: 10.25, kick: false))
        XCTAssertTrue(c.advance(now: 10.5, kick: false))        // predicted beat, no kick needed
        XCTAssertEqual(c.nextBeat ?? 0, 11.0, accuracy: 1e-9)
        // A kick 0.1 s after the beat at 10.5 pulls the next beats half of that later (11.0 -> 11.05).
        XCTAssertFalse(c.advance(now: 10.6, kick: true))
        XCTAssertEqual(c.nextBeat ?? 0, 11.05, accuracy: 1e-9)
        XCTAssertTrue(c.advance(now: 11.05, kick: false))
        XCTAssertEqual(c.nextBeat ?? 0, 11.55, accuracy: 1e-9)
        // A kick far from the grid is ignored.
        XCTAssertFalse(c.advance(now: 11.35, kick: true))
        XCTAssertEqual(c.nextBeat ?? 0, 11.55, accuracy: 1e-9)
    }

    func testUnsteadyOrOddTempoFallsBackToKicks() {
        var c = EdgeBeatClock()
        c.setTempo(bpm: 120, steady: 0.3)
        XCTAssertNil(c.period)
        c.setTempo(bpm: 400, steady: 0.9)
        XCTAssertNil(c.period)
        c.setTempo(bpm: nil, steady: nil)
        XCTAssertNil(c.period)
        c.setTempo(bpm: 90, steady: 0.6)
        XCTAssertEqual(c.period ?? 0, 60.0 / 90, accuracy: 1e-9)
    }

    func testLockIsLetGoAfterEightSecondsWithoutKicks() {
        var c = EdgeBeatClock()
        c.setTempo(bpm: 120, steady: 0.9)
        XCTAssertTrue(c.advance(now: 0, kick: true))
        XCTAssertTrue(c.advance(now: 0.5, kick: false))
        XCTAssertFalse(c.advance(now: 8.1, kick: false))
        XCTAssertNil(c.nextBeat)
    }

    // MARK: sparks

    func testSparkRuleWaitsAtLeastTwoSecondsAndNeedsAJump() {
        var r = EdgeSparkRule()
        var fired = [Int]()
        for step in 1...40 where r.hear(bass: 0.3, overall: 0.3, dt: 0.125) { fired.append(step) }
        // Loud from the start: the first spark comes at 2.0 s (a step counts at most 0.1 s, so step 20),
        // the next is held back by the 2 second gap and by the average having caught up.
        XCTAssertEqual(fired, [20])

        var quiet = EdgeSparkRule()
        for _ in 0..<20 { XCTAssertFalse(quiet.hear(bass: 0.1, overall: 0.1, dt: 0.125)) }
        XCTAssertTrue(quiet.hear(bass: 0.9, overall: 0.7, dt: 0.125))     // a big moment
        XCTAssertFalse(quiet.hear(bass: 0.9, overall: 0.7, dt: 0.125))    // too soon after
    }

    func testEnergyMixesBassAndOverall() {
        XCTAssertEqual(EdgeSparkRule.energy(bass: 0.8, overall: 0.4), 0.6, accuracy: tol)
    }

    func testSparkHeightAndBrightness() {
        let s = EdgeSparks.Spark(x: 0.5, y0: 10, speed: 20, life: 1, age: 0.5, active: true)
        XCTAssertEqual(EdgeSparks.height(of: s), 18.5, accuracy: tol)
        XCTAssertEqual(EdgeSparks.alpha(of: s, limit: 44), 0.3535534, accuracy: 1e-5)
        // Near the top of the layer it dims so it is never cut off.
        XCTAssertEqual(EdgeSparks.alpha(of: s, limit: 20), 0.0326277, accuracy: 1e-5)
        var gone = s
        gone.active = false
        XCTAssertEqual(EdgeSparks.alpha(of: gone, limit: 44), 0)
        // Fades in over the first 0.08 s.
        let fresh = EdgeSparks.Spark(x: 0.5, y0: 0, speed: 20, life: 1, age: 0.04, active: true)
        XCTAssertEqual(EdgeSparks.alpha(of: fresh, limit: 44), 0.5 * pow(0.96, 1.5), accuracy: 1e-5)
    }

    func testTenSlotsAreReusedAndSparksDie() {
        var sparks = EdgeSparks()
        XCTAssertEqual(sparks.items.count, 10)
        XCTAssertFalse(sparks.anyActive)
        for _ in 0..<10 { sparks.spawn { _ in 7 } }
        XCTAssertEqual(sparks.items.filter { $0.active }.count, 10)
        sparks.step(dt: 0.1)
        sparks.spawn { _ in 7 }                                   // the 11th takes over the oldest slot
        XCTAssertEqual(sparks.items.count, 10)
        XCTAssertEqual(sparks.items.filter { $0.active }.count, 10)
        for s in sparks.items {
            XCTAssertEqual(s.y0, 7)
            XCTAssertGreaterThanOrEqual(s.x, 0.15)
            XCTAssertLessThanOrEqual(s.x, 0.85)
        }
        for _ in 0..<20 { sparks.step(dt: 0.1) }                  // 2 s, longer than any life
        XCTAssertFalse(sparks.anyActive)
        XCTAssertEqual(sparks.packed(limit: 44).count, 30)
        // Every spark's brightness (the third number of each three) is 0 once it is gone.
        let packed = sparks.packed(limit: 44)
        XCTAssertEqual((0..<10).map { packed[$0 * 3 + 2] }, [Float](repeating: 0, count: 10))
    }

    // MARK: the extras (glow, bounce, voice line)

    private let kickBands: [Float] = [0.9, 0.9, 0.2, 0.2, 0.2, 0.2, 0.2, 0.2]
    private func stepExtras(_ e: inout EdgeExtras, _ bands: [Float], now: Double = 0,
                            options: EdgeExtrasOptions = EdgeExtrasOptions(), cue: EdgeVoiceCue = .unknown,
                            playing: Bool = true, dt: Float = 1.0 / 60) {
        e.step(bands: bands, playing: playing, dt: dt, now: now, phase: 0, intensity: 1, options: options, cue: cue,
               columns: [Float](repeating: 0.5, count: 24), reach: 32)
    }

    func testKickLightsGlowAndBounceThenTheyDecay() {
        var e = EdgeExtras()
        stepExtras(&e, kickBands)
        XCTAssertEqual(e.glow, 0.8679105, accuracy: 1e-4)
        XCTAssertEqual(e.pulse, 0.8607080, accuracy: 1e-4)
        // 21 more frames (22 in all, about 0.37 s): the glow is nearly gone.
        for _ in 0..<21 { stepExtras(&e, kickBands) }
        XCTAssertEqual(e.glow, 0.0443046, accuracy: 1e-4)
    }

    func testTogglesTurnTheEffectsOff() {
        var e = EdgeExtras()
        var o = EdgeExtrasOptions()
        o.kickGlow = false
        o.beatSync = false
        stepExtras(&e, kickBands, options: o)
        XCTAssertEqual(e.glow, 0)
        XCTAssertEqual(e.pulse, 0)
    }

    func testPausedExtrasSettleToRest() {
        var e = EdgeExtras()
        for _ in 0..<30 { stepExtras(&e, kickBands) }
        XCTAssertFalse(e.atRest)
        for _ in 0..<400 { stepExtras(&e, kickBands, playing: false) }
        XCTAssertTrue(e.atRest)
    }

    func testVoiceLineGate() {
        var e = EdgeExtras()
        let voiceBands: [Float] = [0, 0, 0, 0.8, 0.8, 0.8, 0, 0]
        for _ in 0..<120 { stepExtras(&e, voiceBands, cue: .singing) }
        XCTAssertEqual(e.voiceGate, 1, accuracy: 0.01)
        XCTAssertGreaterThan(e.voice.max() ?? 0, 0.3)
        for _ in 0..<240 { stepExtras(&e, voiceBands, cue: .quiet) }
        XCTAssertEqual(e.voiceGate, 0, accuracy: 0.01)
        for _ in 0..<240 { stepExtras(&e, voiceBands, cue: .unknown) }
        XCTAssertEqual(e.voiceGate, 0.35, accuracy: 0.01)
        var off = EdgeExtras()
        var o = EdgeExtrasOptions()
        o.voiceLine = false
        for _ in 0..<60 { stepExtras(&off, voiceBands, options: o, cue: .singing) }
        XCTAssertEqual(off.voiceGate, 0, accuracy: 0.001)
    }

    func testVoiceLevelIsTheMeanOfTheMidBands() {
        XCTAssertEqual(EdgeExtras.voiceLevel([0, 0, 0, 0.3, 0.6, 0.9, 1, 1]), 0.6, accuracy: tol)
        XCTAssertEqual(EdgeExtras.voiceLevel([0.5]), 0)
    }

    func testVoiceCueFromTheSongMap() {
        XCTAssertEqual(EdgeVoiceCue.cue(map: nil, seconds: 5), .unknown)
        XCTAssertEqual(EdgeVoiceCue.cue(map: SongMap(duration: 100), seconds: 5), .unknown)
        let map = SongMap(duration: 100, singing: [[10, 20], [40, 50]])
        XCTAssertEqual(EdgeVoiceCue.cue(map: map, seconds: 15), .singing)
        XCTAssertEqual(EdgeVoiceCue.cue(map: map, seconds: 20), .quiet)
        XCTAssertEqual(EdgeVoiceCue.cue(map: map, seconds: 45), .singing)
        XCTAssertEqual(EdgeVoiceCue.cue(map: map, seconds: 5), .quiet)
    }

    // MARK: wipe and sweep

    func testWipeRunsLeftToRight() {
        var w = EdgeColourWipe()
        w.startWipe(from: .milk, to: .milk, now: 10)
        XCTAssertEqual(w.progress(now: 10.45), 0.5, accuracy: tol)
        XCTAssertEqual(w.front(now: 10.45), 0.5, accuracy: tol)
        XCTAssertEqual(w.weight(at: 0.2, now: 10.45), 1, accuracy: tol)
        XCTAssertEqual(w.weight(at: 0.44, now: 10.45), 0.5, accuracy: tol)
        XCTAssertEqual(w.weight(at: 0.9, now: 10.45), 0, accuracy: tol)
        XCTAssertEqual(w.weight(at: 0.5, now: 10), 0, accuracy: tol)          // nothing yet at the start
        XCTAssertEqual(w.weight(at: 1.0, now: 11), 1, accuracy: tol)          // everything at the end
        XCTAssertEqual(w.weight(at: 0.0, now: 11), 1, accuracy: tol)
        XCTAssertTrue(w.isActive(now: 10.5))
        XCTAssertFalse(w.isActive(now: 10.9))
    }

    func testSweepComesInFromTheRightAndMeetsTheOldColour() {
        var w = EdgeColourWipe()
        w.startSweep(from: .milk, to: .milk, begin: 100, duration: 10)
        XCTAssertEqual(w.weight(at: 0.9, now: 100), 0, accuracy: tol)
        XCTAssertEqual(w.weight(at: 0.56, now: 105), 0.5, accuracy: tol)      // the meeting point is at 0.5
        XCTAssertEqual(w.weight(at: 0.9, now: 105), 1, accuracy: tol)
        XCTAssertEqual(w.weight(at: 0.1, now: 105), 0, accuracy: tol)         // the old colour holds the left
        XCTAssertEqual(w.weight(at: 0.0, now: 110), 1, accuracy: tol)         // finally all new
        XCTAssertEqual(w.progress(now: 120), 1)
    }

    func testNoWipeMeansNewColourEverywhere() {
        let w = EdgeColourWipe()
        XCTAssertEqual(w.weight(at: 0.3, now: 5), 1)
        XCTAssertFalse(w.isActive(now: 5))
    }

    func testBlendWindowProgress() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let w = EdgeBlendWindow(start: start, duration: 10, incomingKey: "k")
        XCTAssertEqual(w.progress(at: start.addingTimeInterval(-3)), 0)
        XCTAssertEqual(w.progress(at: start.addingTimeInterval(2.5)), 0.25, accuracy: 1e-9)
        XCTAssertEqual(w.progress(at: start.addingTimeInterval(99)), 1)
        XCTAssertTrue(w.isRunning(at: start.addingTimeInterval(9.9)))
        XCTAssertFalse(w.isRunning(at: start.addingTimeInterval(10)))
    }

    // MARK: motions

    func testNewMotionSettings() {
        XCTAssertNil(EdgeMotionMath.spring(.snappy))
        XCTAssertNil(EdgeMotionMath.spring(.punchy))
        XCTAssertEqual(EdgeMotionMath.spring(.liquid)?.omega, 3.5)
        XCTAssertEqual(EdgeMotionMath.spring(.liquid)?.zeta, 1)
        XCTAssertEqual(EdgeMotionMath.spring(.flow)?.omega, 9)
        XCTAssertEqual(EdgeMotionMath.spring(.elastic)?.zeta, 0.28)
        XCTAssertEqual(EdgeMotionMath.shapeTarget(1, mean: 0, motion: .liquid), 0.5, accuracy: tol)
        XCTAssertEqual(EdgeMotionMath.flowTarget(own: 1, inner: 0), 0.55, accuracy: tol)
        XCTAssertEqual(EdgeVizMotion.allCases.count, 7)
    }

    func testSnappyIsFasterThanPunchy() {
        var snappy = EdgeState(), punchy = EdgeState()
        let loud = [Float](repeating: 1, count: 8)
        snappy.step(bands: loud, playing: true, dt: 0.1, intensity: 1, motion: .snappy)
        punchy.step(bands: loud, playing: true, dt: 0.1, intensity: 1, motion: .punchy)
        XCTAssertEqual(snappy.raw[0], 0.9641685, accuracy: 1e-4)
        XCTAssertGreaterThan(snappy.raw[0], punchy.raw[0])
    }

    func testElasticOvershootsAndLiquidDoesNot() {
        var elastic = (position: Float(0), velocity: Float(0))
        var liquid = (position: Float(0), velocity: Float(0))
        for _ in 0..<3 {
            elastic = EdgeMotionMath.step(position: elastic.position, velocity: elastic.velocity, target: 1, dt: 0.1, motion: .elastic)
            liquid = EdgeMotionMath.step(position: liquid.position, velocity: liquid.velocity, target: 1, dt: 0.1, motion: .liquid)
        }
        XCTAssertEqual(elastic.position, 1.3998466, accuracy: 1e-3)    // well past the mark
        XCTAssertLessThan(liquid.position, 1)
    }

    func testBeatBounceLiftsTheMiddleMost() {
        let loud = [Float](repeating: 0.5, count: 8)
        var plain = EdgeState(), bounced = EdgeState()
        plain.step(bands: loud, playing: true, dt: 0.05, intensity: 1, motion: .punchy)
        bounced.step(bands: loud, playing: true, dt: 0.05, intensity: 1, motion: .punchy, pulse: 1)
        XCTAssertGreaterThan(bounced.raw[0], plain.raw[0])
        XCTAssertGreaterThan(bounced.raw[11], bounced.raw[0])
        XCTAssertEqual(bounced.raw[11], bounced.raw[12], accuracy: tol)
    }

    func testBassInTheMiddleTrebleAtTheEnds() {
        var s = EdgeState()
        let bassOnly: [Float] = [1, 1, 0, 0, 0, 0, 0, 0]
        for _ in 0..<30 { s.step(bands: bassOnly, playing: true, dt: 0.05, intensity: 1, motion: .punchy) }
        XCTAssertGreaterThan(s.raw[11], s.raw[0] + 0.3)
        XCTAssertEqual(s.raw[5], s.raw[18], accuracy: tol)
    }

    // MARK: colours

    func testNewColours() {
        XCTAssertEqual(EdgePalette.make(.rainbow, cover: nil).mode, 1)
        XCTAssertEqual(EdgePalette.make(.heat, cover: nil).mode, 2)
        XCTAssertEqual(EdgePalette.make(.silver, cover: nil).mode, 0)
        XCTAssertEqual(EdgePalette.make(.silver, cover: nil).strength, 1)
        let c = RGBColor(r: 1, g: 0, b: 1)
        let neon = EdgePalette.make(.neon, cover: nil, neon: c)
        XCTAssertEqual(neon.left, CoverColorMath.towardWhite(c, amount: 0.1))
        XCTAssertEqual(neon.left, neon.right)
        XCTAssertEqual(EdgePalette.make(.milk, cover: c), .milk)
        XCTAssertTrue(EdgeVizColour.cover.usesCover)
        XCTAssertTrue(EdgeVizColour.twoTone.usesCover)
        XCTAssertFalse(EdgeVizColour.neon.usesCover)
        XCTAssertFalse(EdgeVizColour.rainbow.usesCover)
        XCTAssertEqual(EdgeVizColour.allCases.count, 7)
    }

    func testHexColours() throws {
        let orange = try XCTUnwrap(EdgeHex.parse("#FF8000"))
        XCTAssertEqual(orange.r, 1, accuracy: 1e-9)
        XCTAssertEqual(orange.g, 128.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(orange.b, 0, accuracy: 1e-9)
        XCTAssertEqual(EdgeHex.string(orange), "#FF8000")
        XCTAssertNotNil(EdgeHex.parse("00e5ff"))
        XCTAssertNil(EdgeHex.parse("#GG0000"))
        XCTAssertNil(EdgeHex.parse("#FFF"))
        XCTAssertEqual(EdgeHex.string(RGBColor(r: 2, g: -1, b: 0.5)), "#FF0080")
    }

    // MARK: height and settings

    func testHeights() {
        XCTAssertEqual(EdgeHeight.small.headroom, 24)
        XCTAssertEqual(EdgeHeight.medium.headroom, 36)
        XCTAssertEqual(EdgeHeight.tall.headroom, 52)
        XCTAssertEqual(EdgeHeight.medium.headroom, EdgeLiquid.headroom)
    }

    func testOldSettingsLoadWithDefaults() throws {
        let old = #"{"style":"silk","intensity":1.5,"motion":"punchy","colour":"milk"}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(EdgeVizSettings.self, from: old)
        XCTAssertEqual(s.style, .silk)
        XCTAssertEqual(s.intensity, 1.5)
        XCTAssertEqual(s.motion, .punchy)
        XCTAssertEqual(s.colour, .milk)
        XCTAssertTrue(s.beatSync)
        XCTAssertTrue(s.kickGlow)
        XCTAssertTrue(s.sparks)
        XCTAssertTrue(s.voiceLine)
        XCTAssertEqual(s.height, .medium)
        XCTAssertEqual(s.barLook, .frosted)
        XCTAssertEqual(s.neonHex, "#00E5FF")
    }

    func testUnknownNewValuesFallBackToDefaults() throws {
        let odd = #"{"style":"mist","height":"huge","barLook":"glass","neonHex":7,"beatSync":false}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(EdgeVizSettings.self, from: odd)
        XCTAssertEqual(s.style, .mist)
        XCTAssertEqual(s.height, .medium)
        XCTAssertEqual(s.barLook, .frosted)
        XCTAssertEqual(s.neonHex, "#00E5FF")
        XCTAssertFalse(s.beatSync)
    }

    func testSettingsRoundTripAndCleaning() throws {
        var s = EdgeVizSettings(style: .pearls, intensity: 0.8, motion: .elastic, colour: .neon)
        s.height = .tall
        s.barLook = .black
        s.sparks = false
        s.neonHex = "#FF00AA"
        let back = try JSONDecoder().decode(EdgeVizSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        s.neonHex = "nonsense"
        XCTAssertEqual(s.cleaned.neonHex, EdgeHex.defaultNeon)
        XCTAssertEqual(EdgeVizSettings().height, .medium)
        XCTAssertEqual(EdgeBarLook.allCases.count, 2)
    }
}
