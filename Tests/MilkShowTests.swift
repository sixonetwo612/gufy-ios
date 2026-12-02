import XCTest
@testable import GufyPlayer

// The pure helpers behind the full-screen Milk view (Sources/Core/MilkShow.swift).
final class MilkShowTests: XCTestCase {
    func testFramesPerSecond() {
        XCTAssertEqual(MilkShow.framesPerSecond(lowPower: false, thermal: .nominal), 60)
        XCTAssertEqual(MilkShow.framesPerSecond(lowPower: false, thermal: .fair), 60)
        XCTAssertEqual(MilkShow.framesPerSecond(lowPower: true, thermal: .nominal), 30)
        XCTAssertEqual(MilkShow.framesPerSecond(lowPower: false, thermal: .serious), 30)
        XCTAssertEqual(MilkShow.framesPerSecond(lowPower: false, thermal: .critical), 30)
    }

    func testChangeEveryIsCleaned() {
        XCTAssertEqual(MilkShow.cleanChangeEvery(40), 40)
        XCTAssertEqual(MilkShow.cleanChangeEvery(10), 10)
        XCTAssertEqual(MilkShow.cleanChangeEvery(15), 20)
        XCTAssertEqual(MilkShow.cleanChangeEvery(0), 20)
    }

    func testFixedPreset() {
        XCTAssertNil(MilkShow.fixedPreset(saved: "shuffle", names: ["A", "B"]))
        XCTAssertEqual(MilkShow.fixedPreset(saved: "B", names: ["A", "B"]), 1)
        XCTAssertNil(MilkShow.fixedPreset(saved: "Gone", names: ["A", "B"]))
        XCTAssertNil(MilkShow.fixedPreset(saved: "A", names: []))
    }

    func testNeighbourWraps() {
        XCTAssertEqual(MilkShow.neighbour(of: 0, step: -1, count: 70), 69)
        XCTAssertEqual(MilkShow.neighbour(of: 69, step: 1, count: 70), 0)
        XCTAssertEqual(MilkShow.neighbour(of: 5, step: 1, count: 70), 6)
        XCTAssertEqual(MilkShow.neighbour(of: 0, step: 1, count: 0), 0)
    }

    func testPretendAtTimeZero() {
        let input = MilkShow.pretend(clock: 0)
        XCTAssertEqual(input.energies.x, 0.32, accuracy: 1e-5)
        XCTAssertEqual(input.energies.y, 0.05, accuracy: 1e-5)
        XCTAssertEqual(input.energies.z, 0.02, accuracy: 1e-5)
        XCTAssertEqual(input.left.count, 512)
        XCTAssertEqual(input.right.count, 512)
        XCTAssertEqual(input.bands.count, 8)
        XCTAssertEqual(input.left[0], 0, accuracy: 1e-6)       // sin(0) twice
        XCTAssertEqual(input.right[0], 0.35, accuracy: 1e-5)   // 0.35 * cos(0) + 0.2 * sin(0)
    }

    func testPretendEnergiesAtAQuarterSecond() {
        // beat = 0.5: low = 0.02 + 0.3 * e^-3.5, mid = 0.05 + 0.02 * sin(0.75), high = 0.02 + 0.015 * sin(1.75)
        let input = MilkShow.pretend(clock: 0.25)
        XCTAssertEqual(input.energies.x, 0.029059, accuracy: 1e-5)
        XCTAssertEqual(input.energies.y, 0.063633, accuracy: 1e-5)
        XCTAssertEqual(input.energies.z, 0.034760, accuracy: 1e-5)
    }

    func testBeatNeedsAJumpAndWaits() {
        var beat = MilkBeat()
        for _ in 0..<100 { _ = beat.hear(low: 0.1, dt: 0.1) }
        XCTAssertFalse(beat.hear(low: 0.1, dt: 0.1))     // steady: no beat
        XCTAssertTrue(beat.hear(low: 0.3, dt: 0.1))      // a jump
        XCTAssertFalse(beat.hear(low: 0.3, dt: 0.1))     // still inside the quarter second
    }

    func testShufflePickIsRandomButNeverTheCurrentOne() {
        // xorshift32 from seed 1 gives 270369 first; 270369 % 70 = 29.
        var shuffle = MilkShuffle(seed: 1)
        XCTAssertEqual(shuffle.pick(count: 70, except: 5), 29)
        // Asked to avoid that very one, it takes the next number instead.
        var again = MilkShuffle(seed: 1)
        XCTAssertNotEqual(again.pick(count: 70, except: 29), 29)
        for current in 0..<5 {
            XCTAssertNotEqual(shuffle.pick(count: 5, except: current), current)
        }
        XCTAssertEqual(shuffle.pick(count: 1, except: 0), 0)
    }

    func testShuffleTiming() {
        var shuffle = MilkShuffle(seed: 1)
        // Hold 20 s: nothing before the time is up, even on a beat.
        XCTAssertNil(shuffle.advance(dt: 16, hold: 20, beat: true, count: 70, current: 5))
        // Time is up (exactly 20) but no beat: it waits.
        XCTAssertNil(shuffle.advance(dt: 4, hold: 20, beat: false, count: 70, current: 5))
        // 30 s is one and a half times the hold: it moves without a beat.
        XCTAssertEqual(shuffle.advance(dt: 10, hold: 20, beat: false, count: 70, current: 5), 29)
        XCTAssertEqual(shuffle.held, 0)
        // A beat at the time moves it at once.
        var onBeat = MilkShuffle(seed: 1)
        XCTAssertEqual(onBeat.advance(dt: 20, hold: 20, beat: true, count: 70, current: 5), 29)
    }

    func testShuffleNeverMovesWithOneOrNoPresets() {
        var shuffle = MilkShuffle(seed: 1)
        XCTAssertNil(shuffle.advance(dt: 100, hold: 20, beat: true, count: 1, current: 0))
        XCTAssertNil(shuffle.advance(dt: 100, hold: 20, beat: true, count: 0, current: 0))
    }

    func testShuffleHoldHasAFloorOfTwoSeconds() {
        var shuffle = MilkShuffle(seed: 1)
        XCTAssertNil(shuffle.advance(dt: 1, hold: 0.5, beat: true, count: 70, current: 0))
        XCTAssertNotNil(shuffle.advance(dt: 1, hold: 0.5, beat: true, count: 70, current: 0))
    }
}
