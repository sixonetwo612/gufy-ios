import XCTest
@testable import GufyPlayer

// The numbers behind a crossfaded song change (Sources/Core/Crossfade.swift).
final class CrossfadeTests: XCTestCase {
    func testSecondsRule() {
        XCTAssertEqual(CrossfadeRules.seconds(chosen: 6, outSeconds: 240, inSeconds: 200, albumNeighbours: false), 6)
        XCTAssertEqual(CrossfadeRules.seconds(chosen: 6, outSeconds: 12, inSeconds: 200, albumNeighbours: false), 4)
        XCTAssertEqual(CrossfadeRules.seconds(chosen: 6, outSeconds: 240, inSeconds: 9, albumNeighbours: false), 3)
        XCTAssertEqual(CrossfadeRules.seconds(chosen: 6, outSeconds: 240, inSeconds: 200, albumNeighbours: true), 0)
        XCTAssertEqual(CrossfadeRules.seconds(chosen: 0, outSeconds: 240, inSeconds: 200, albumNeighbours: false), 0)
    }

    func testChosenSeconds() {
        let defaults = UserDefaults(suiteName: "CrossfadeTests")!
        defaults.removePersistentDomain(forName: "CrossfadeTests")
        XCTAssertEqual(CrossfadeRules.chosenSeconds(defaults), 0)
        defaults.set(8, forKey: CrossfadeRules.key)
        XCTAssertEqual(CrossfadeRules.chosenSeconds(defaults), 8)
        defaults.set(7, forKey: CrossfadeRules.key)
        XCTAssertEqual(CrossfadeRules.chosenSeconds(defaults), 0)
    }

    func testGainsAreEqualPower() {
        let first = CrossfadePlan.gains(frame: 0, of: 2)
        XCTAssertEqual(first.out, 0.9238795, accuracy: 1e-6)
        XCTAssertEqual(first.in, 0.3826834, accuracy: 1e-6)
        let second = CrossfadePlan.gains(frame: 1, of: 2)
        XCTAssertEqual(second.out, 0.3826834, accuracy: 1e-6)
        XCTAssertEqual(second.in, 0.9238795, accuracy: 1e-6)
        // Power stays 1 all the way through, and the old song only ever gets quieter.
        var last: Float = 2
        for i in 0..<1000 {
            let g = CrossfadePlan.gains(frame: i, of: 1000)
            XCTAssertEqual(g.out * g.out + g.in * g.in, 1, accuracy: 1e-5)
            XCTAssertLessThan(g.out, last)
            last = g.out
        }
    }

    func testMix() {
        let quiet = CrossfadePlan.mix(out: [0.5, 0.5], incoming: [0, 0])
        XCTAssertEqual(quiet[0], 0.46193975, accuracy: 1e-6)
        XCTAssertEqual(quiet[1], 0.19134172, accuracy: 1e-6)
        XCTAssertEqual(CrossfadePlan.mix(out: [1, 1], incoming: [1, 1]), [1, 1])
        XCTAssertEqual(CrossfadePlan.mix(out: [-1, -1], incoming: [-1, -1]), [-1, -1])
        XCTAssertEqual(CrossfadePlan.mix(out: [0.1, 0.2, 0.3], incoming: [0]).count, 1)
    }

    func testSpliceSameRate() {
        let s = CrossfadePlan.splice(endA: 441000, rateA: 44100, startB: 22050, rateB: 44100, fade: 4)
        XCTAssertEqual(s.outgoingEnd, 5.0, accuracy: 1e-9)
        XCTAssertEqual(s.fromFrame, 0)
        XCTAssertEqual(s.toFrame, 220500)
        XCTAssertEqual(s.incomingFrom, 4.5, accuracy: 1e-9)
        XCTAssertEqual(s.blendSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(s.incomingOffset, -0.5, accuracy: 1e-9)
        XCTAssertEqual(s.rate, 44100)
    }

    func testSpliceMixedRates() {
        let s = CrossfadePlan.splice(endA: 480000, rateA: 48000, startB: 0, rateB: 44100, fade: 2)
        XCTAssertEqual(s.outgoingEnd, 7.0, accuracy: 1e-9)
        XCTAssertEqual(s.toFrame, 132300)
        XCTAssertEqual(s.incomingFrom, 2.0, accuracy: 1e-9)
        XCTAssertEqual(s.incomingOffset, -1.0, accuracy: 1e-9)
    }

    // Off must be exactly the gapless join.
    func testNoFadeIsTheGaplessJoin() {
        for (endA, rateA, startB, rateB) in [(441000, 44100.0, 0, 44100.0), (9_600_000, 48000.0, 43218, 44100.0),
                                             (30000, 44100.0, 100, 96000.0)] {
            XCTAssertEqual(CrossfadePlan.splice(endA: endA, rateA: rateA, startB: startB, rateB: rateB, fade: 0),
                           GaplessPlan.splice(endA: endA, rateA: rateA, startB: startB, rateB: rateB))
        }
    }

    // The join file's length minus the fade's incoming frames is the gapless tail, so the incoming song carries on
    // from the exact frame after the mixed part.
    func testIncomingCarriesOnAfterTheFade() {
        for fade in [2.0, 4.0, 6.0, 8.0, 12.0] {
            let s = CrossfadePlan.splice(endA: 10_000_000, rateA: 48000, startB: 1234, rateB: 44100, fade: fade)
            let fadeFrames = s.toFrame - Int((GaplessPlan.tailSeconds * 44100).rounded())
            XCTAssertEqual(s.incomingFrom * 44100, Double(1234 + fadeFrames), accuracy: 1e-6)
        }
    }
}
