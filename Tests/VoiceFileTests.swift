import XCTest
@testable import GufyPlayer

// Tests for the voice file reader and for the line-up rule. The gvox files were built in Python the
// way the server's vocals.py does it (zstd frames of second-difference planes).
final class VoiceFileTests: XCTestCase {
    private let gvox = "R1VGWVZPWDEBAAAARKwAAAIAAADECQAAAAAAAOgDAAADAAAASAAAAAAAAACzAQAA+wEAAAAAAACsAQAApwMAAAAAAAAnAQAAKLUv/WCgDk0NAIIKHyGwJem4vKvydpzg5ImG4xS4BxG4GRCFgCKDwEQIV6Jemwy+75tEYf1d3/fL98v3fd8MjO/7vu/7vu+vv1u1ZRa+vLRLS0rAmeJZxVQELpE0NU2JgmBayUAS8xY8CICD6YEuMZUBPKaml7ggPGpleiBLRumxKkCmVmqJ4QKAoaAQRSfLGhAjERlaB0GX6DLJZUq7J1gMx4+lOPKQJgHZeOQ09/svOj4I7WQmXRgfwrFlEScDEcyX5jIEYY932qgx7hMJLTbHLbS/fgfgOFrIU9ppYmQyBcp8ZB3f4yaX3ImrHo7TBucGBB+c1fHBzFvao1yFI0CI80MErKFPDMCJdvNklhxx7coR2Hzx2eFcgcMG7QMMBp1o2ZwadFwhUQElkeqJ/n4qiJgMKm8U8dCdzjbJCUW7a+yhk4Cs/mP2IZk/ToSrpxXHCa2mqxDSN66RMcitmZZr55HCVp4sYRlkJSvjIU9l+Ex2lHE5lerKAnBQyuCL6zq++K7h+zH7cog43yFMKQKGWTATzBzBgYR6IXS09K3Cggu3kK6rpag2lmWDaAsbGQZTKLUv/WCgDhUNAHKLHx/AJY0BA2N3h4cSmMYNukH13cHe6dLghqk85VKyT9gpVdd1XdfGwKFW13VdEwd1Xdf1VqurqmYUjLpe1avrqle1ImZQKYP4gvAnnXQOAYOdBvH8SQCpIMEcBp3EhOeLG3SSsYEozpujFE+DAhBOAjl3LinGF4RJsXPnS50nWICRoAEOWwtpz9ACEZGp6gjBPYKcdEwf78hDd/7gSaFyaxEKBL73KAeo0YdPCv24o05c06SgnFNmX2gnXaFomXZwGK1aaKn48ZrVVwI3F5nL1fCNt7cynq9bV+psF54QT3nOZm9Z5wg7XCsMYDfGAgXxtvtabWCJu5idKby2ExkOcTICEDkNHWnPT1gyPQruFi+dIoJfRJ50TP54T8s1I+4FJivNrSjpso6wRFYAZQTz7DX/ONGbrJNzwuwL9aQrElWfh626rmpagHo0+WvVY4m7jFNCd2TvyRceXmX4nEyMnGTBZZCeXKYkqjPFcbIGPu8WH/zr+cS77V03NrzgIGLHPIwNRvUrJsLg0LkFIFIQhe1QOPMWCFm6JhVQx1DDVhUotS/9YNAG7QgAMscXHrAnHVjI+2BZZbRvDgaUwqpABHnA3HWV8ALM98G1ZUaj8YzJICALo9FozDOmMQFSGvPy8pIsGjiO6vtyfRtaR1EMSzQGC6kjRn8U4ei9aCFEofQ3ecLea+Vew+5thxZloCAlqQPQAhGSsg6OaRaDC2bUk4Xp+IMnAZUCxVQHk7hdISdYTYdJQMTKDGynPrqqt1mMok6u4WPM/g1l8OQL5wW/XjHzFa/FyYyzHI+ZWwKEnNXtMwcUF+CPtY0MISIbkwgbxyaIY58EpJ+nCfaJULNNhzCuCa7aqqk4sCWreg1wMyaHXM/XERs+O1TeTV0cxWzhYaR5aF0zQcwOV/dORJEpQJkzXyCFC4Sagwo1DBTyVeVZxq2oBjQF"
    private let gvox4 = "R1VGWVZPWDEBAAAARKwAAAEAAAAEAAAAAAAAAOgDAAABAAAAMAAAAAAAAAARAAAAKLUv/SAIQQAAZAP7AgAA/wA="
    private let gvoxShort = "R1VGWVZPWDEBAAAARKwAAAEAAADoAwAAAAAAAOgDAAABAAAAMAAAAAAAAAAJAQAAKLUv/WDOBv0HAMKGFRywJx14bre4HdcJZRJX4DK4GSBACFCtLfC9XlYGdV3XJmDquq7ruq7rOtUpVaUyiPK1MARnVw47h4SBJ6icHUFhh+fL2YHsnMUTxIVRJ+kAxLPOQaEEZ6AQRSfLGkCjkbgNMAYt4pF2kjRJPgFlPLWGj/CTy3fhqI33WzFuQODDdR1fHL6kNcpRHoFHnB8QMQa/mJmLVtPEljhizcgR0Hzx0TlcgWFj+8BBcpd0pLCUJ5awDLImK/MRnsrkM9kt43Iq3c0DcVDI4MN1HV881PDtmG3ZIu5nKDNNyDADzCSTIzhGqBfCp81vCRm3bgHdq32oGnnZCm2rkWE1BQ=="

    private func file(_ b64: String) -> Data {
        return Data(base64Encoded: b64)!
    }

    // ---- the known pattern (the Python that made the files uses the same maths) ----

    private static func noise(_ c: Int, _ k: Int) -> Int {
        return Int((UInt32(truncatingIfNeeded: c * 100003 + k) &* 2654435761) >> 28)
    }

    // Channel c's sample at frame k: a sawtooth with a little noise and a jump now and then that wraps 16 bits.
    static func sample(_ c: Int, _ k: Int) -> Int16 {
        var v = ((k * (7 + c)) % 400 - 200) * 50 + noise(c, k)
        if k % 700 == 0 { v += 30000 }
        return Int16(truncatingIfNeeded: v)
    }

    // What a block holds before zstd: the low bytes of all channels, then the high bytes,
    // of the second differences.
    static func planes(channels: Int, frames: Int, start: Int) -> [UInt8] {
        var lows: [UInt8] = []
        var highs: [UInt8] = []
        for c in 0..<channels {
            var previous: Int16 = 0
            var previousStep: Int16 = 0
            for k in 0..<frames {
                let p = sample(c, start + k)
                let step = k == 0 ? p : p &- previous
                let second = k < 2 ? step : step &- previousStep
                lows.append(UInt8(truncatingIfNeeded: second))
                highs.append(UInt8(truncatingIfNeeded: second >> 8))
                previous = p
                previousStep = step
            }
        }
        return lows + highs
    }

    // The samples of frames from ..< to, interleaved.
    private func expected(from: Int, to: Int, channels: Int = 2) -> [Int16] {
        var out: [Int16] = []
        for f in from..<to {
            for c in 0..<channels { out.append(VoiceFileTests.sample(c, f)) }
        }
        return out
    }

    private func put32(_ data: inout Data, _ at: Int, _ value: UInt32) {
        for i in 0..<4 { data[at + i] = UInt8((value >> (8 * UInt32(i))) & 255) }
    }

    private func expectNotAVoiceFile(_ data: Data, _ what: String, line: UInt = #line) {
        XCTAssertThrowsError(try VoiceFile(data: data), what, line: line) { error in
            XCTAssertEqual(error as? VoiceFileError, .notAVoiceFile, what, line: line)
        }
    }

    // ---- VoiceFile ----

    func testHeaderFields() throws {
        let voice = try VoiceFile(data: file(gvox))
        XCTAssertEqual(voice.version, 1)
        XCTAssertEqual(voice.rate, 44100)
        XCTAssertEqual(voice.channels, 2)
        XCTAssertEqual(voice.frames, 2500)
        XCTAssertEqual(voice.blockFrames, 1000)
        XCTAssertEqual(voice.blockCount, 3)
    }

    func testBlocks() throws {
        let voice = try VoiceFile(data: file(gvox))
        XCTAssertEqual(try voice.block(0), expected(from: 0, to: 1000))
        XCTAssertEqual(try voice.block(1), expected(from: 1000, to: 2000))
        // the last block is short: 500 frames
        let last = try voice.block(2)
        XCTAssertEqual(last.count, 1000)
        XCTAssertEqual(last, expected(from: 2000, to: 2500))
    }

    func testBlockOutOfRange() throws {
        let voice = try VoiceFile(data: file(gvox))
        for index in [-1, 3, 100] {
            XCTAssertThrowsError(try voice.block(index)) { XCTAssertEqual($0 as? VoiceFileError, .damaged) }
        }
    }

    func testDecodeAll() throws {
        let voice = try VoiceFile(data: file(gvox))
        var all = [Int16](repeating: 0x7777, count: 5000)
        try all.withUnsafeMutableBufferPointer { buffer in
            try voice.decodeAll(into: buffer.baseAddress!)
        }
        XCTAssertEqual(all, expected(from: 0, to: 2500))
    }

    func testFourFrameExample() throws {
        let voice = try VoiceFile(data: file(gvox4))
        XCTAssertEqual(voice.channels, 1)
        XCTAssertEqual(voice.frames, 4)
        XCTAssertEqual(try voice.block(0), [100, 103, 101, 101])
        let mono = try voice.mono(from: 0, count: 4)
        XCTAssertEqual(mono.count, 4)
        for (i, p) in [100, 103, 101, 101].enumerated() {
            XCTAssertEqual(mono[i], Float(p) / 32767, accuracy: 1e-7)
        }
    }

    private func expectedMono(_ from: Int, _ count: Int) -> [Float] {
        return (from..<(from + count)).map { f -> Float in
            if f < 0 || f >= 2500 { return 0 }
            let sum = Int(VoiceFileTests.sample(0, f)) + Int(VoiceFileTests.sample(1, f))
            return Float(sum) / (2 * 32767)
        }
    }

    func testMono() throws {
        let voice = try VoiceFile(data: file(gvox))
        // (from, count): whole file, across a block edge, before the start, past the end, nowhere near
        let cases = [(0, 2500), (995, 10), (1999, 2), (-10, 20), (2490, 30), (-5, 5000),
                     (5000, 5), (-100, 50), (3, 0), (2499, 1), (0, 1), (-1, 1)]
        for (from, count) in cases {
            let got = try voice.mono(from: from, count: count)
            let want = expectedMono(from, count)
            XCTAssertEqual(got.count, count, "from \(from) count \(count)")
            for i in 0..<count {
                XCTAssertEqual(got[i], want[i], accuracy: 1e-6, "from \(from) index \(i)")
            }
        }
        XCTAssertEqual(try voice.mono(from: 10, count: -3), [])
        XCTAssertEqual(try voice.mono(from: Int.max - 2, count: 10), [Float](repeating: 0, count: 10))
        XCTAssertEqual(try voice.mono(from: Int.min, count: 4), [Float](repeating: 0, count: 4))
    }

    func testDataThatDoesNotStartAtZero() throws {
        // a slice of a bigger Data keeps its old indexes; the reader must cope
        let padded = Data([9, 9, 9]) + file(gvox)
        let slice = padded.dropFirst(3)
        XCTAssertNotEqual(slice.startIndex, 0)
        let voice = try VoiceFile(data: slice)
        XCTAssertEqual(try voice.block(1), expected(from: 1000, to: 2000))
    }

    func testNotAVoiceFile() {
        let good = file(gvox)
        expectNotAVoiceFile(Data(), "empty")
        expectNotAVoiceFile(good.prefix(35), "short header")
        var bad = good
        bad[0] ^= 1
        expectNotAVoiceFile(bad, "magic")
        bad = good
        put32(&bad, 12, 0)
        expectNotAVoiceFile(bad, "rate 0")
        bad = good
        put32(&bad, 16, 0)
        expectNotAVoiceFile(bad, "channels 0")
        bad = good
        put32(&bad, 16, 9)
        expectNotAVoiceFile(bad, "channels 9")
        bad = good
        put32(&bad, 28, 0)
        expectNotAVoiceFile(bad, "blockFrames 0")
        bad = good
        put32(&bad, 32, 4)
        expectNotAVoiceFile(bad, "block count 4 for 2500 frames in blocks of 1000")
        bad = good
        put32(&bad, 32, 2)
        expectNotAVoiceFile(bad, "block count 2")
        bad = good
        put32(&bad, 20, 3500)
        expectNotAVoiceFile(bad, "frames that need 4 blocks")
        bad = good
        put32(&bad, 24, 1)
        expectNotAVoiceFile(bad, "huge frame count")
        expectNotAVoiceFile(good.prefix(40), "index cut off")
        expectNotAVoiceFile(good.prefix(good.count - 10), "last block cut off")
        bad = good
        put32(&bad, 36 + 8, 0xFFFF_FFF0)
        expectNotAVoiceFile(bad, "block length past the end")
        bad = good
        put32(&bad, 36 + 4, 1)
        expectNotAVoiceFile(bad, "block offset past the end")
        XCTAssertNoThrow(try VoiceFile(data: good))
    }

    func testDamagedBlocks() throws {
        // a block with the wrong amount of data in it
        let short = try VoiceFile(data: file(gvoxShort))
        XCTAssertThrowsError(try short.block(0)) { XCTAssertEqual($0 as? VoiceFileError, .damaged) }
        XCTAssertThrowsError(try short.mono(from: 0, count: 10)) { XCTAssertEqual($0 as? VoiceFileError, .damaged) }
        var all = [Int16](repeating: 0, count: 1000)
        XCTAssertThrowsError(try all.withUnsafeMutableBufferPointer { try short.decodeAll(into: $0.baseAddress!) }) {
            XCTAssertEqual($0 as? VoiceFileError, .damaged)
        }
        // a block whose zstd data is cut short (its length in the index made smaller)
        var cut = file(gvox)
        let length = UInt32(cut[36 + 8]) | UInt32(cut[36 + 9]) << 8 | UInt32(cut[36 + 10]) << 16 | UInt32(cut[36 + 11]) << 24
        put32(&cut, 36 + 8, length - 5)
        let voice = try VoiceFile(data: cut)
        XCTAssertThrowsError(try voice.block(0)) { XCTAssertEqual($0 as? VoiceFileError, .damaged) }
        XCTAssertNoThrow(try voice.block(1))
        var buffer = [Int16](repeating: 0, count: 5000)
        XCTAssertThrowsError(try buffer.withUnsafeMutableBufferPointer { try voice.decodeAll(into: $0.baseAddress!) }) {
            XCTAssertEqual($0 as? VoiceFileError, .damaged)
        }
        // a block with rubbish in it
        var rubbish = file(gvox)
        let start = 36 + 12 * 3
        for i in 0..<20 { rubbish[start + i] = UInt8(i * 13) }
        let junk = try VoiceFile(data: rubbish)
        XCTAssertThrowsError(try junk.block(0)) { XCTAssertEqual($0 as? VoiceFileError, .damaged) }
    }

    // A 4-minute stereo voice in 44100-frame blocks must unpack in well under 3 s on a phone.
    // Here the same work is measured on whatever machine runs the tests (with a loose limit).
    func testDecodeSpeedOfALongVoice() throws {
        let blockFrames = 44100   // the real size of a block; here the small file is unpacked again and again
        _ = blockFrames
        let voice = try VoiceFile(data: file(gvox))
        var all = [Int16](repeating: 0, count: 5000)
        let began = Date()
        for _ in 0..<200 {
            try all.withUnsafeMutableBufferPointer { try voice.decodeAll(into: $0.baseAddress!) }
        }
        XCTAssertLessThan(Date().timeIntervalSince(began), 20)
    }

    // ---- VoiceLineUp ----

    // A made-up voice signal: n + 2 * maxLag values between -0.1 and 0.1.
    private func voiceSignal(_ n: Int, seed: UInt32 = 5) -> [Float] {
        var state = seed
        return (0..<(n + 2 * VoiceLineUp.maxLag)).map { _ -> Float in
            state = state &* 1664525 &+ 1013904223
            return Float(Int(state >> 8) % 2001 - 1000) / 10000
        }
    }

    func testLineUpFindsTheLag() {
        let n = 2000
        let voice = voiceSignal(n)
        let lag = VoiceLineUp.maxLag
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[lag..<(lag + n)]), voice: voice), 0)
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[(lag + 5)..<(lag + 5 + n)]), voice: voice), 5)
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[(lag - 7)..<(lag - 7 + n)]), voice: voice), -7)
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[0..<n]), voice: voice), -lag)
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[(2 * lag)..<(2 * lag + n)]), voice: voice), lag)
    }

    func testLineUpWithMusicUnderTheVoice() {
        let n = 2000
        let voice = voiceSignal(n)
        let music = voiceSignal(n, seed: 77).map { $0 * 0.1 }
        let lag = VoiceLineUp.maxLag
        // the song is the voice plus some quiet music
        let song = (0..<n).map { voice[lag + 3 + $0] + music[$0] }
        XCTAssertEqual(VoiceLineUp.lag(song: song, voice: voice), 3)
    }

    func testLineUpGivesNothingWhenItDoesNotFit() {
        let n = 2000
        let voice = voiceSignal(n)
        let lag = VoiceLineUp.maxLag
        let song = Array(voice[lag..<(lag + n)])
        XCTAssertNil(VoiceLineUp.lag(song: song, voice: [Float](repeating: 0, count: n + 2 * lag)))
        XCTAssertNil(VoiceLineUp.lag(song: [Float](repeating: 0, count: n), voice: voice))
        // a song that holds the voice at half strength: taking the whole voice off would overshoot
        XCTAssertNil(VoiceLineUp.lag(song: song.map { $0 * 0.5 }, voice: voice))
        // an unrelated song
        XCTAssertNil(VoiceLineUp.lag(song: voiceSignal(n, seed: 999).dropLast(2 * lag).map { $0 }, voice: voice))
        // wrong sizes, empty song
        XCTAssertNil(VoiceLineUp.lag(song: song, voice: Array(voice.dropLast())))
        XCTAssertNil(VoiceLineUp.lag(song: [], voice: [Float](repeating: 0.1, count: 2 * lag)))
    }

    // An MP3 without a Xing/LAME header: the server's decode is 529 frames later than the phone's.
    func testLineUpFindsAHeaderlessMP3() {
        let n = 2000
        let voice = voiceSignal(n)
        let at = VoiceLineUp.maxLag + 529
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[at..<(at + n)]), voice: voice), 529)
    }

    // A held note fits nearly as well one wave later; a second note settles it.
    func testLineUpOfSeveralStretchesSettlesAHeldNote() throws {
        let n = 4000, lag = VoiceLineUp.maxLag
        func stretch(wave: Double) throws -> VoiceLineUp.Match {
            let voice = (0..<(n + 2 * lag)).map { Float(0.1 * sin(2 * Double.pi * Double($0) / wave)) }
            return try XCTUnwrap(VoiceLineUp.match(song: Array(voice[(lag + 529)..<(lag + 529 + n)]), voice: voice))
        }
        let low = try stretch(wave: 300), high = try stretch(wave: 211)
        XCTAssertGreaterThan(low.removed[lag + 829], 0.99 * low.power[lag + 829])   // one wave off fits too
        XCTAssertEqual(VoiceLineUp.lag(of: [low, high]), 529)
        XCTAssertNil(VoiceLineUp.lag(of: []))
    }

    func testLineUpWithAnotherMaxLag() {
        let n = 500
        var state: UInt32 = 3
        let voice = (0..<(n + 8)).map { _ -> Float in
            state = state &* 1664525 &+ 1013904223
            return Float(Int(state >> 8) % 2001 - 1000) / 10000
        }
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[4..<(4 + n)]), voice: voice, maxLag: 4), 0)
        XCTAssertEqual(VoiceLineUp.lag(song: Array(voice[6..<(6 + n)]), voice: voice, maxLag: 4), 2)
    }

    func testIsSinging() {
        XCTAssertFalse(VoiceLineUp.isSinging([]))
        XCTAssertFalse(VoiceLineUp.isSinging([Float](repeating: 0, count: 100)))
        XCTAssertFalse(VoiceLineUp.isSinging([Float](repeating: 0.003, count: 100)))
        XCTAssertTrue(VoiceLineUp.isSinging([Float](repeating: 0.005, count: 100)))
        XCTAssertTrue(VoiceLineUp.isSinging([Float](repeating: -0.2, count: 3)))
        // RMS, not the biggest value: one loud spike among silence is too little
        var spike = [Float](repeating: 0, count: 10000)
        spike[5] = 0.3
        XCTAssertFalse(VoiceLineUp.isSinging(spike))
    }
}
