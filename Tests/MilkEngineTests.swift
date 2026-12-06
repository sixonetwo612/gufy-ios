import XCTest
@testable import GufyPlayer

// The Milk visualizer's engine: the desktop's rules checked against numbers worked out by hand and by the
// desktop's own Rust code (the default Look's packed words, the hearing and beat rules).
final class MilkEngineTests: XCTestCase {
    private let tol: Float = 1e-4

    private func engine(_ selected: Int = 0, aspect: Float = 16.0 / 9.0) -> MilkEngine {
        MilkEngine(selected: selected, aspect: aspect, size: (width: 480, height: 270))
    }

    // Some fake music: moving bands, a wobbling wave, and bass that jumps every 20 frames.
    private func music(_ frame: Int, loud: Bool) -> MilkInput {
        var input = MilkInput()
        if loud {
            let bass: Float = frame % 20 == 0 ? 6 : 1
            input.energies = SIMD3<Float>(bass, 1.5, 2)
            for i in 0..<8 { input.bands[i] = 0.5 + 0.5 * sinf(Float(frame) * 0.1 + Float(i)) }
            for i in 0..<MilkInput.waveLength {
                input.left[i] = 0.6 * sinf(Float(i) * 0.05 + Float(frame) * 0.2)
                input.right[i] = 0.6 * cosf(Float(i) * 0.04 + Float(frame) * 0.1)
            }
        }
        return input
    }

    private func isFinite(_ vertices: [MilkVertex]) -> Bool {
        vertices.allSatisfy { v in
            v.pos.x.isFinite && v.pos.y.isFinite && v.uv.x.isFinite && v.uv.y.isFinite
                && v.colour.x.isFinite && v.colour.y.isFinite && v.colour.z.isFinite && v.colour.w.isFinite
        }
    }

    // MARK: the preset list

    func testSeventyPresetsInTheDesktopOrder() {
        let presets = MilkEngine.presets
        XCTAssertEqual(presets.count, 72, "the desktop's 70, then Cover Pulse and Cover Kaleido")
        XCTAssertEqual(presets[0].name, "Milk Bloom")
        XCTAssertEqual(presets[0].tip, "A ring of the sound itself, drifting outward and warping as it goes")
        XCTAssertEqual(presets[54].name, "Pinwheel")
        XCTAssertEqual(presets[55].name, "Twin Spiral")
        XCTAssertEqual(presets[63].name, "Solar Wind")
        XCTAssertEqual(presets[69].name, "Gufy Bounce")
        XCTAssertEqual(presets[70].name, "Cover Pulse")
        XCTAssertEqual(presets[71].name, "Cover Kaleido")
        XCTAssertEqual(Set(presets.map { $0.name }).count, 72, "every name is different")
    }

    // MARK: the packed words

    func testUniformCountIs116() {
        XCTAssertEqual(MilkEngine.uniformWords, 116)
        XCTAssertEqual(MilkLook.wordsPerWarp, 48)
        let e = engine()
        XCTAssertEqual(e.uniforms.count, 116)
        e.step(dt: 1.0 / 30.0, input: MilkInput(), colours: [], feel: MilkFeel())
        XCTAssertEqual(e.uniforms.count, 116)
    }

    func testDefaultLookPacksLikeTheDesktop() {
        // Rust: Look::default().for_frame(1.0, 0.0, &Feel::default()), words in order.
        let words = MilkLook().pack(k: 1, warpClock: 0, feel: MilkFeel())
        XCTAssertEqual(words.count, 48)
        let expected: [Int: Float] = [
            0: 1, 1: 1, 2: 0, 3: 0, 4: 0.5, 5: 0.5, 6: 0, 7: 0, 8: 1, 9: 1, 10: 0.98, 11: 0,
            38: 0, 39: 0, 40: 0, 41: 1, 42: 0, 43: 0,
            44: 8.323714, 45: 11.031707, 46: 7.5700226, 47: 12.624649,
        ]
        for (index, want) in expected { XCTAssertEqual(words[index], want, accuracy: tol, "word \(index)") }
        // The wave words (12...37) are all zero for a plain look.
        for index in 12...37 { XCTAssertEqual(words[index], 0, accuracy: tol, "word \(index)") }
    }

    func testFeelScalesTheWarpAndTheTrails() {
        var look = MilkLook()
        look.zoom = 1.1
        look.warp = 2
        look.decay = 0.9
        var feel = MilkFeel()
        feel.motion = 2
        feel.warp = 3
        feel.trails = 1
        let words = look.pack(k: 1, warpClock: 0, feel: feel)
        XCTAssertEqual(words[0], 1.2, accuracy: tol)        // zoom 1 + 0.1 * motion 2
        XCTAssertEqual(words[3], 6, accuracy: tol)          // warp 2 * 3
        // trails = 1: gone = 0.1 * (1 - 0.5 * 1.9) = 0.005
        XCTAssertEqual(words[10], 0.995, accuracy: tol)
    }

    func testTailOfTheUniformsForASinglePreset() {
        let e = engine(0)
        e.step(dt: 1.0 / 30.0, input: MilkInput(), colours: [], feel: MilkFeel())
        let tail = Array(e.uniforms[96..<116])
        XCTAssertEqual(tail[0], 1, accuracy: tol)               // the cut amount
        XCTAssertEqual(tail[1], 0, accuracy: tol)               // the whole picture
        XCTAssertEqual(tail[3], 0, accuracy: tol)               // no second preset
        XCTAssertEqual(tail[4], 1.0 / 480.0, accuracy: 1e-7)
        XCTAssertEqual(tail[5], 1.0 / 270.0, accuracy: 1e-7)
        XCTAssertEqual(tail[6], 1, accuracy: tol)
        XCTAssertEqual(tail[7], 270.0 / 480.0, accuracy: tol)
        XCTAssertEqual(tail[8], 1, accuracy: tol)               // gamma
        XCTAssertEqual(tail[18], 1, accuracy: tol)              // saturation
    }

    func testDoublePresetFillsTheSecondHalfAndTheTail() {
        let e = engine(55)   // Twin Spiral
        e.step(dt: 1.0 / 30.0, input: MilkInput(), colours: [], feel: MilkFeel())
        XCTAssertTrue(e.hasSecond)
        XCTAssertEqual(e.uniforms[96 + 3], 1, accuracy: tol)
        XCTAssertEqual(e.uniforms[96 + 1], Float(MilkPattern.circle.rawValue), accuracy: tol)
        // The second half's warp holds the galaxy's zoom of 0.992 in its first word.
        XCTAssertEqual(e.uniforms[48], 0.992, accuracy: tol)
        // And the first holds the drain's: 0.985 - 0.012 * (bassAtt - 1), with the bass heard as 1.
        XCTAssertEqual(e.uniforms[0], 0.985, accuracy: tol)
    }

    // MARK: stepping

    func testSilenceAndLoudBassStayUnderTheCap() {
        for index in [0, 4, 12, 26, 30, 33, 47, 59, 63, 69] {
            for loud in [false, true] {
                let e = engine(index)
                for frame in 0..<60 {
                    e.step(dt: 1.0 / 60.0, input: music(frame, loud: loud), colours: [], feel: MilkFeel())
                    let draw = e.draw
                    XCTAssertLessThanOrEqual(draw.copied.count, MilkFrame.mostVertices)
                    XCTAssertLessThanOrEqual(draw.blended.count, MilkFrame.mostVertices)
                    XCTAssertLessThanOrEqual(draw.additive.count, MilkFrame.mostVertices)
                }
            }
        }
    }

    func testEveryPresetRunsWithoutNaNOrInfinity() {
        // A palette of the real size: a loop of three colours.
        let colours = MilkPalette.loop([SIMD3<UInt8>(220, 40, 60), SIMD3<UInt8>(40, 90, 220), SIMD3<UInt8>(240, 220, 90)])
        for aspect: Float in [0.46, 1.78] {
            let size = aspect < 1 ? (width: 220, height: 480) : (width: 480, height: 270)
            for index in 0..<MilkEngine.presets.count {
                let e = MilkEngine(selected: index, aspect: aspect, size: size)
                for frame in 0..<120 {
                    e.step(dt: 1.0 / 30.0, input: music(frame, loud: frame % 3 != 0), colours: colours, feel: MilkFeel())
                    let name = MilkEngine.presets[index].name
                    XCTAssertTrue(e.uniforms.allSatisfy { $0.isFinite }, "\(name) at aspect \(aspect), frame \(frame): uniforms")
                    XCTAssertTrue(isFinite(e.draw.copied) && isFinite(e.draw.blended) && isFinite(e.draw.additive), "\(name) at aspect \(aspect), frame \(frame): vertices")
                    XCTAssertLessThanOrEqual(e.draw.additive.count, MilkFrame.mostVertices)
                    if e.uniforms.contains(where: { !$0.isFinite }) { return }
                }
            }
        }
    }

    func testTheSameInputGivesTheSamePicture() {
        // The random numbers are seeded, so two engines agree to the last vertex.
        let first = engine(4), second = engine(4)
        for frame in 0..<40 {
            first.step(dt: 1.0 / 30.0, input: music(frame, loud: true), colours: [], feel: MilkFeel())
            second.step(dt: 1.0 / 30.0, input: music(frame, loud: true), colours: [], feel: MilkFeel())
        }
        XCTAssertEqual(first.draw, second.draw)
        XCTAssertEqual(first.uniforms, second.uniforms)
    }

    // MARK: choosing a preset

    func testSelectClampsAndIgnoresTheSameOne() {
        let e = engine(3)
        e.select(3)
        XCTAssertFalse(e.isCutting)
        e.select(500)
        XCTAssertEqual(e.selected, 71)
        e.select(-4)
        XCTAssertEqual(e.selected, 0)
    }

    func testSoftCutLastsTheTransitionTimeThenTheOldOneIsGone() {
        let e = engine(0)
        e.transitionSeconds = 1
        for frame in 0..<5 { e.step(dt: 0.05, input: music(frame, loud: true), colours: [], feel: MilkFeel()) }
        XCTAssertFalse(e.hasSecond)
        e.select(5)   // Liquid Chrome, a single preset
        XCTAssertTrue(e.isCutting)
        XCTAssertTrue(e.hasSecond, "the old preset is held as B during the cut")
        // Half a second in: still cutting, A and B both there.
        for frame in 0..<10 { e.step(dt: 0.05, input: music(frame, loud: true), colours: [], feel: MilkFeel()) }
        XCTAssertTrue(e.isCutting)
        XCTAssertTrue(e.hasSecond)
        XCTAssertEqual(e.uniforms[96 + 3], 1, accuracy: tol)
        XCTAssertEqual(e.uniforms[96], 0.5, accuracy: 0.02, "the amount is about half way")
        // A full second and a bit: done, B is gone.
        for frame in 0..<12 { e.step(dt: 0.05, input: music(frame, loud: true), colours: [], feel: MilkFeel()) }
        XCTAssertFalse(e.isCutting)
        XCTAssertFalse(e.hasSecond)
        XCTAssertEqual(e.uniforms[96], 1, accuracy: tol)
        XCTAssertEqual(e.uniforms[96 + 3], 0, accuracy: tol)
    }

    func testSoftCutIntoADoublePresetEndsWithItsSecondHalf() {
        let e = engine(0)
        e.transitionSeconds = 0.5
        e.step(dt: 0.05, input: MilkInput(), colours: [], feel: MilkFeel())
        e.select(57)   // Mirror Tide, patched with plasma
        for _ in 0..<15 { e.step(dt: 0.05, input: MilkInput(), colours: [], feel: MilkFeel()) }
        XCTAssertFalse(e.isCutting)
        XCTAssertTrue(e.hasSecond)
        XCTAssertEqual(e.pattern, .plasma)
    }

    func testZeroTransitionCutsAtOnce() {
        let e = engine(0)
        e.transitionSeconds = 0
        e.step(dt: 0.05, input: MilkInput(), colours: [], feel: MilkFeel())
        e.select(2)
        e.step(dt: 0.05, input: MilkInput(), colours: [], feel: MilkFeel())
        XCTAssertFalse(e.isCutting)
        XCTAssertFalse(e.hasSecond)
    }

    // MARK: hearing and beats

    func testHearingConstantsOnTheFirstFrame() {
        // Rust: from rest, energy 1 at 30 fps: avg = 0.2*0 + 0.8*1 = 0.8; long avg = 0.9*0 + 0.1*1 = 0.1,
        // so now = 1 / 0.1 = 10 and held = 0.8 / 0.1 = 8.
        var hearing = MilkHearing()
        let heard = hearing.hear(SIMD3<Float>(1, 1, 1), dt: 1.0 / 30.0)
        for i in 0..<3 {
            XCTAssertEqual(heard.now[i], 10, accuracy: 1e-3)
            XCTAssertEqual(heard.held[i], 8, accuracy: 1e-3)
        }
        XCTAssertEqual(hearing.frames, 1)
    }

    func testHearingOfSilenceIsOne() {
        var hearing = MilkHearing()
        let heard = hearing.hear(SIMD3<Float>(0, 0, 0), dt: 1.0 / 30.0)
        for i in 0..<3 {
            XCTAssertEqual(heard.now[i], 1, accuracy: tol)
            XCTAssertEqual(heard.held[i], 1, accuracy: tol)
        }
    }

    func testHearingSlowsDownAfterFiftyFrames() {
        // Frame 50 on uses the slow rate 0.992, frames before use 0.9.
        var hearing = MilkHearing()
        for _ in 0..<50 { _ = hearing.hear(SIMD3<Float>(1, 1, 1), dt: 1.0 / 30.0) }
        let before = hearing.longAvg.x
        XCTAssertEqual(before, 1 - powf(0.9, 50), accuracy: 1e-4)
        _ = hearing.hear(SIMD3<Float>(0, 0, 0), dt: 1.0 / 30.0)
        XCTAssertEqual(hearing.longAvg.x, before * 0.992, accuracy: 1e-5)
    }

    func testABeatIsAJumpOfTheBassAboveWhatItHasBeenDoing() {
        let e = engine(0)
        var feel = MilkFeel()
        feel.reactivity = 1
        // A steady bass of 1 for 30 frames: no beat.
        for _ in 0..<30 {
            var input = MilkInput()
            input.energies = SIMD3<Float>(1, 1, 1)
            e.step(dt: 1.0 / 30.0, input: input, colours: [], feel: feel)
            XCTAssertFalse(e.music.beat)
        }
        // Then a jump to 8: now[0] > 1.32, now[0] > held[0] * 1.05, and long enough since the last beat.
        var jump = MilkInput()
        jump.energies = SIMD3<Float>(8, 1, 1)
        e.step(dt: 1.0 / 30.0, input: jump, colours: [], feel: feel)
        XCTAssertTrue(e.music.beat)
        XCTAssertEqual(e.music.kick, 1, accuracy: tol)
        // The next frame is also loud, but it is only 0.033 s since the beat, under 0.16 s: no beat.
        e.step(dt: 1.0 / 30.0, input: jump, colours: [], feel: feel)
        XCTAssertFalse(e.music.beat)
        XCTAssertLessThan(e.music.kick, 1)
    }

    func testAQuietRiseIsNotABeat() {
        let e = engine(0)
        for _ in 0..<30 {
            var input = MilkInput()
            input.energies = SIMD3<Float>(1, 1, 1)
            e.step(dt: 1.0 / 30.0, input: input, colours: [], feel: MilkFeel())
        }
        // A rise to 1.1 gives now of about 1.1, under 1.32.
        var small = MilkInput()
        small.energies = SIMD3<Float>(1.1, 1, 1)
        e.step(dt: 1.0 / 30.0, input: small, colours: [], feel: MilkFeel())
        XCTAssertFalse(e.music.beat)
    }

    func testTheKickDiesAwayWithAHalfLifeOfNinetyMilliseconds() {
        let e = engine(0)
        for _ in 0..<30 {
            var input = MilkInput()
            input.energies = SIMD3<Float>(1, 1, 1)
            e.step(dt: 1.0 / 30.0, input: input, colours: [], feel: MilkFeel())
        }
        var jump = MilkInput()
        jump.energies = SIMD3<Float>(8, 1, 1)
        e.step(dt: 1.0 / 30.0, input: jump, colours: [], feel: MilkFeel())
        XCTAssertEqual(e.music.kick, 1, accuracy: tol)
        // A steady energy at the new level is not a beat, and the kick halves every 0.09 s.
        let quiet = MilkInput()
        e.step(dt: 0.09, input: quiet, colours: [], feel: MilkFeel())
        XCTAssertEqual(e.music.kick, 0.5, accuracy: 0.01)
    }

    func testTheStepIsClampedToAReasonableTime() {
        let e = engine(0)
        e.step(dt: 5, input: MilkInput(), colours: [], feel: MilkFeel())
        XCTAssertEqual(e.music.dt, 0.1, accuracy: 1e-6)
        e.step(dt: 0, input: MilkInput(), colours: [], feel: MilkFeel())
        XCTAssertEqual(e.music.dt, 1.0 / 240.0, accuracy: 1e-6)
        e.step(dt: .nan, input: MilkInput(), colours: [], feel: MilkFeel())
        XCTAssertEqual(e.music.dt, 1.0 / 30.0, accuracy: 1e-6)
    }

    func testWrongSizedInputIsPaddedNotACrash() {
        let e = engine(0)
        var input = MilkInput()
        input.bands = [0.5, 0.5]
        input.left = [0.1]
        input.right = []
        e.step(dt: 1.0 / 30.0, input: input, colours: [], feel: MilkFeel())
        XCTAssertEqual(e.music.bands.count, 8)
        XCTAssertEqual(e.music.left.count, MilkInput.waveLength)
        XCTAssertEqual(e.music.right.count, MilkInput.waveLength)
    }
}
