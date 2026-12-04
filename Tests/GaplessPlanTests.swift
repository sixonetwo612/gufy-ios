import XCTest
@testable import GufyPlayer

// The numbers behind a gapless song change.
final class GaplessPlanTests: XCTestCase {
    private func signal() -> [Float] {
        SilenceFinderTests.signal(zerosBefore: 44100, tone: 88200, zerosAfter: 66150)
    }

    func testStartFrame() {
        XCTAssertEqual(GaplessPlan.startFrame(head: signal(), rate: 44100, trim: true), 43218)
        XCTAssertEqual(GaplessPlan.startFrame(head: signal(), rate: 44100, trim: false), 0)
    }

    func testStartFrameQuietAndEarlySound() {
        let zeros = [Float](repeating: 0, count: 44100)
        XCTAssertEqual(GaplessPlan.startFrame(head: zeros, rate: 44100, trim: true), 0)
        var early = zeros
        early[100] = 0.5
        XCTAssertEqual(GaplessPlan.startFrame(head: early, rate: 44100, trim: true), 0)
    }

    func testStartFrameLongSilenceLeftAlone() {
        let head = SilenceFinderTests.signal(zerosBefore: 31 * 44100, tone: 44100, zerosAfter: 0)
        XCTAssertEqual(GaplessPlan.startFrame(head: head, rate: 44100, trim: true), 0)
    }

    func testEndFrame() {
        let s = signal()
        XCTAssertEqual(GaplessPlan.endFrame(tail: s, tailStart: 0, total: 198450, rate: 44100, trim: true), 136710)
        XCTAssertEqual(GaplessPlan.endFrame(tail: s, tailStart: 0, total: 198450, rate: 44100, trim: false), 198450)
        let part = Array(s[110250...])
        XCTAssertEqual(GaplessPlan.endFrame(tail: part, tailStart: 110250, total: 198450, rate: 44100, trim: true), 136710)
    }

    func testEndFrameQuietAndLongSilence() {
        let zeros = [Float](repeating: 0, count: 44100)
        XCTAssertEqual(GaplessPlan.endFrame(tail: zeros, tailStart: 0, total: 44100, rate: 44100, trim: true), 44100)
        let tail = SilenceFinderTests.signal(zerosBefore: 0, tone: 44100, zerosAfter: 31 * 44100)
        XCTAssertEqual(GaplessPlan.endFrame(tail: tail, tailStart: 0, total: tail.count, rate: 44100, trim: true), tail.count)
    }

    func testEndFrameNeverPastTotal() {
        let tone = SilenceFinderTests.signal(zerosBefore: 0, tone: 88200, zerosAfter: 0)
        XCTAssertEqual(GaplessPlan.endFrame(tail: tone, tailStart: 0, total: 88200, rate: 44100, trim: true), 88200)
    }

    func testSplice() {
        let a = GaplessPlan.splice(endA: 441000, rateA: 44100, startB: 0, rateB: 44100)
        XCTAssertEqual(a.outgoingEnd, 9.0, accuracy: 1e-9)
        XCTAssertEqual(a.fromFrame, 0)
        XCTAssertEqual(a.toFrame, 44100)
        XCTAssertEqual(a.incomingFrom, 0, accuracy: 1e-9)
        XCTAssertEqual(a.rate, 44100)
        XCTAssertEqual(a.blendSeconds, 1.0, accuracy: 1e-9)
        XCTAssertEqual(a.incomingOffset, -1.0, accuracy: 1e-9)
        let b = GaplessPlan.splice(endA: 441000, rateA: 44100, startB: 24000, rateB: 48000)
        XCTAssertEqual(b.outgoingEnd, 9.0, accuracy: 1e-9)
        XCTAssertEqual(b.toFrame, 48000)
        XCTAssertEqual(b.incomingFrom, 0.5, accuracy: 1e-9)
        XCTAssertEqual(b.rate, 48000)
        let c = GaplessPlan.splice(endA: 22050, rateA: 44100, startB: 0, rateB: 44100)
        XCTAssertEqual(c.outgoingEnd, 0, accuracy: 1e-9)
    }

    // Base case that gives nil; each test changes one argument.
    private func reason(currentHow: String = "file", nextOnDisk: Bool = true, outSeconds: Double = 200,
                        inSeconds: Double = 240, inRate: Double = 44100, repeatOne: Bool = false,
                        freeBytes: Int64 = 5_000_000_000, secondsLeft: Double = 20) -> String? {
        GaplessRules.fallbackReason(currentHow: currentHow, nextOnDisk: nextOnDisk, outSeconds: outSeconds,
                                    inSeconds: inSeconds, inRate: inRate, repeatOne: repeatOne,
                                    freeBytes: freeBytes, secondsLeft: secondsLeft)
    }

    func testFallbackReasons() {
        XCTAssertNil(reason())
        XCTAssertEqual(reason(repeatOne: true), "repeat one")
        XCTAssertEqual(reason(currentHow: "streaming mp3"), "streaming")
        XCTAssertNil(reason(currentHow: "streaming"))
        XCTAssertEqual(reason(nextOnDisk: false), "file not on disk")
        XCTAssertEqual(reason(outSeconds: 4), "short")
        XCTAssertEqual(reason(inSeconds: 4.9), "short")
        XCTAssertEqual(reason(inSeconds: 1200, inRate: 48000), "too long")
        XCTAssertNil(reason(inSeconds: 1000, inRate: 48000))
        XCTAssertEqual(reason(freeBytes: 999_999_999), "disk low")
        XCTAssertEqual(reason(secondsLeft: 5.9), "late")
        XCTAssertNil(reason(secondsLeft: 6.0))
        XCTAssertEqual(reason(currentHow: "streaming mp3", repeatOne: true), "repeat one")
    }

    func testTrims() {
        XCTAssertTrue(GaplessRules.trims(skipSilence: true, albumNeighbours: false))
        XCTAssertFalse(GaplessRules.trims(skipSilence: true, albumNeighbours: true))
        XCTAssertFalse(GaplessRules.trims(skipSilence: false, albumNeighbours: false))
    }

    func testAlbumNeighbours() {
        XCTAssertTrue(GaplessRules.albumNeighbours(outAlbum: "A", outDisc: 1, outTrack: 3, inAlbum: "A", inDisc: 1, inTrack: 4))
        XCTAssertFalse(GaplessRules.albumNeighbours(outAlbum: "A", outDisc: 1, outTrack: 3, inAlbum: "A", inDisc: 1, inTrack: 5))
        XCTAssertFalse(GaplessRules.albumNeighbours(outAlbum: "A", outDisc: 1, outTrack: 3, inAlbum: "B", inDisc: 1, inTrack: 4))
        XCTAssertFalse(GaplessRules.albumNeighbours(outAlbum: nil, outDisc: 1, outTrack: 3, inAlbum: nil, inDisc: 1, inTrack: 4))
        XCTAssertTrue(GaplessRules.albumNeighbours(outAlbum: "A", outDisc: nil, outTrack: 3, inAlbum: "A", inDisc: nil, inTrack: 4))
        XCTAssertFalse(GaplessRules.albumNeighbours(outAlbum: "A", outDisc: 1, outTrack: 9, inAlbum: "A", inDisc: 2, inTrack: 1))
        XCTAssertFalse(GaplessRules.albumNeighbours(outAlbum: "", outDisc: 1, outTrack: 3, inAlbum: "", inDisc: 1, inTrack: 4))
    }
}
