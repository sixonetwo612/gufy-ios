import XCTest
@testable import GufyPlayer

// A small generator that gives the same numbers for the same seed.
private struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

final class MoodMixTests: XCTestCase {
    private func songs(_ count: Int, mood: Mood, prefix: String) -> [(key: String, mood: Mood)] {
        return (0..<count).map { (key: "\(prefix)\($0)", mood: mood) }
    }

    func testOnlyMatchingMoodIsPicked() {
        var rng = SeededRNG(state: 1)
        let all = songs(5, mood: .chill, prefix: "c") + songs(5, mood: .dark, prefix: "d")
        let picked = MoodMix.pick(all, mood: .chill, using: &rng)
        XCTAssertEqual(Set(picked), Set((0..<5).map { "c\($0)" }))
        XCTAssertEqual(picked.count, 5)
    }

    func testCappedAtFifty() {
        var rng = SeededRNG(state: 7)
        let picked = MoodMix.pick(songs(80, mood: .happy, prefix: "h"), mood: .happy, using: &rng)
        XCTAssertEqual(picked.count, 50)
        XCTAssertEqual(Set(picked).count, 50)
    }

    func testSameSeedSameOrder() {
        let all = songs(30, mood: .calm, prefix: "k")
        var a = SeededRNG(state: 42)
        var b = SeededRNG(state: 42)
        XCTAssertEqual(MoodMix.pick(all, mood: .calm, using: &a), MoodMix.pick(all, mood: .calm, using: &b))
    }

    func testNoMatchGivesEmpty() {
        var rng = SeededRNG(state: 3)
        XCTAssertTrue(MoodMix.pick(songs(4, mood: .dark, prefix: "d"), mood: .happy, using: &rng).isEmpty)
    }

    func testUnknownRawValueIsNil() {
        XCTAssertNil(MoodMix.mood(fromRaw: "grumpy"))
        XCTAssertEqual(MoodMix.mood(fromRaw: "melancholy"), .melancholy)
    }
}
