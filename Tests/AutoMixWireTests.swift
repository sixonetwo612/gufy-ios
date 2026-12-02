import XCTest
@testable import GufyPlayer

final class AutoMixWireTests: XCTestCase {
    private let zeros = String(repeating: "0", count: 32)
    private let ones = String(repeating: "1", count: 32)

    private func hex(_ s: String) -> Data {
        var bytes: [UInt8] = []
        var index = s.startIndex
        while index < s.endIndex {
            let next = s.index(index, offsetBy: 2)
            bytes.append(UInt8(s[index..<next], radix: 16)!)
            index = next
        }
        return Data(bytes)
    }

    // MARK: names

    func testDefaultSettingsName() {
        XCTAssertEqual(AutoMixKey.settings(rate: 44100, options: AutoMixOptions()),
                       "v7p10_44100_11_nokey_200010_free_auto")
    }

    func testChangedSettingsName() {
        var options = AutoMixOptions()
        options.longBlends = true
        options.keyShift = true
        options.matchTempo = false
        XCTAssertEqual(AutoMixKey.settings(rate: 48000, options: options), "v7p10_48000_10_nokey_211010_free_auto")
    }

    func testWholeName() {
        XCTAssertEqual(AutoMixKey.make(outHash: zeros, inHash: ones, rate: 44100, options: AutoMixOptions()),
                       zeros + "_" + ones + "_v7p10_44100_11_nokey_200010_free_auto_1000")
    }

    func testAutoTradeFlipsTheSixthBit() {
        var options = AutoMixOptions()
        options.autoTrade = true
        XCTAssertEqual(AutoMixKey.settings(rate: 44100, options: options), "v7p10_44100_11_nokey_200011_free_auto")
    }

    func testOptionsAndAdviceEncodeTheNewKeys() throws {
        let options = String(decoding: try JSONEncoder().encode(AutoMixOptions()), as: UTF8.self)
        XCTAssertTrue(options.contains("\"auto_trade\":false"))
        let advice = String(decoding: try JSONEncoder().encode(AutoMixAdvice.none), as: UTF8.self)
        XCTAssertTrue(advice.contains("\"avoid_trade\":false"))
    }

    func testOldJSONWithoutTheNewKeysStillDecodes() throws {
        let o = #"{"trim_silence":true,"match_tempo":false,"models":false,"key_shift":true,"long_blends":false,"ways_out":false,"tight_beats":true}"#
        let options = try JSONDecoder().decode(AutoMixOptions.self, from: Data(o.utf8))
        XCTAssertFalse(options.autoTrade)
        XCTAssertFalse(options.matchTempo)
        XCTAssertTrue(options.keyShift)
        let a = #"{"avoid_lock":false,"most_stretch":1.0,"most_pulses":32,"avoid_key_shift":false,"avoid_long":false}"#
        let advice = try JSONDecoder().decode(AutoMixAdvice.self, from: Data(a.utf8))
        XCTAssertEqual(advice, AutoMixAdvice.none)
    }

    func testOtherEngineReplacesTheFirstPart() {
        let name = AutoMixKey.make(outHash: zeros, inHash: ones, rate: 44100, options: AutoMixOptions(), engine: "v6p9")
        XCTAssertEqual(name, zeros + "_" + ones + "_v6p9_44100_11_nokey_200010_free_auto_1000")
    }

    private func reason(_ name: String) -> String {
        return "this engine names the blend \(name), not x: the server's copy of the engine is another version of the player's"
    }

    func testServerNameIsReadFromTheReason() {
        let name = zeros + "_" + ones + "_v6p9_44100_11_nokey_200010_free_auto_1000"
        XCTAssertEqual(AutoMixKey.serverName(fromReason: reason(name), outHash: zeros, inHash: ones), name)
    }

    func testServerNameNeedsTheSameSongs() {
        let name = zeros + "_" + ones + "_v6p9_44100_11_nokey_200010_free_auto_1000"
        let other = String(repeating: "2", count: 32)
        XCTAssertNil(AutoMixKey.serverName(fromReason: reason(name), outHash: other, inHash: ones))
    }

    func testServerNameIgnoresOtherReasons() {
        XCTAssertNil(AutoMixKey.serverName(fromReason: "disk full", outHash: zeros, inHash: ones))
    }

    func testServerNameRefusesOddCharacters() {
        let spaced = zeros + "_" + ones + "_v6p9 44100_11_nokey_200010_free_auto_1000"
        let slashed = zeros + "_" + ones + "_v6p9/44100_11_nokey_200010_free_auto_1000"
        XCTAssertNil(AutoMixKey.serverName(fromReason: reason(spaced), outHash: zeros, inHash: ones))
        XCTAssertNil(AutoMixKey.serverName(fromReason: reason(slashed), outHash: zeros, inHash: ones))
    }

    // MARK: the ask

    private func askJSON(_ ask: AutoMixAsk) throws -> NSDictionary {
        let data = try JSONEncoder().encode(ask)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    func testAskHasExactlyThe13Keys() throws {
        let ask = AutoMixAsk(key: "K", rate: 44100, earliest: 120, position: 100, inDuration: 200, options: AutoMixOptions())
        let expected: NSDictionary = [
            "key": "K", "rate": 44100, "earliest": 120.0, "position": 100.0, "in_duration": 200.0,
            "options": ["trim_silence": true, "match_tempo": true, "models": false, "key_shift": false,
                        "long_blends": false, "ways_out": false, "tight_beats": true, "auto_trade": false] as NSDictionary,
            "keys": NSNull(), "out_gain": 1.0, "in_gain": 1.0,
            "advice": ["avoid_lock": false, "most_stretch": 1.0, "most_pulses": 32,
                       "avoid_key_shift": false, "avoid_long": false, "avoid_trade": false] as NSDictionary,
            "cues": NSNull(), "out_name": "", "in_name": ""
        ]
        XCTAssertEqual(try askJSON(ask), expected)
    }

    func testAskWithoutDurationSendsNull() throws {
        let ask = AutoMixAsk(key: "K", rate: 44100, earliest: 0, position: 0, inDuration: nil, options: AutoMixOptions())
        let json = try askJSON(ask)
        XCTAssertEqual(json.count, 13)
        XCTAssertTrue(json["in_duration"] is NSNull)
    }

    // MARK: states

    func testStateKinds() {
        XCTAssertEqual(AutoMixState(state: "ready", reason: nil).kind, .ready)
        XCTAssertEqual(AutoMixState(state: "queued", reason: nil).kind, .queued)
        XCTAssertEqual(AutoMixState(state: "working", reason: nil).kind, .working)
        XCTAssertEqual(AutoMixState(state: "failed", reason: "x").kind, .failed)
        XCTAssertEqual(AutoMixState(state: "unavailable", reason: nil).kind, .unavailable)
        XCTAssertEqual(AutoMixState(state: "missing", reason: nil).kind, .missing)
        XCTAssertEqual(AutoMixState(state: "weird", reason: nil).kind, .other)
    }

    func testAnalysisKnownWithEverything() throws {
        let json = #"{"hash":"ab","state":"ready","ready":true,"rates":[48000]}"#
        let known = try JSONDecoder().decode(AnalysisKnown.self, from: Data(json.utf8))
        XCTAssertEqual(known, AnalysisKnown(hash: "ab", state: "ready", ready: true, rates: [48000]))
    }

    func testAnalysisKnownWithMissingKeys() throws {
        let json = #"{"hash":"ab","state":"missing","ready":false,"needs_upload":true}"#
        let known = try JSONDecoder().decode(AnalysisKnown.self, from: Data(json.utf8))
        XCTAssertEqual(known.rates, [])
        XCTAssertNil(known.reason)
        XCTAssertTrue(known.needsUpload)
        XCTAssertFalse(known.isBusy)
    }

    // MARK: gzip and entry

    private let vectorA = "1f8b0800000000000203d36665000385242803041ad21c58e10000413e5d2a22000000"
    private let vectorB = "1f8b08080000000002ff656e7472792e62696e00d36665000385242803041ad21c58e10000413e5d2a22000000"
    private let vectorC = "1f8b08000000000002036364800026280d00b9ddf60010000000"

    func testInflateWithoutFileName() throws {
        XCTAssertEqual(try Gzip.inflate(hex(vectorA)).count, 34)
    }

    func testEntryWithoutFileName() throws {
        let entry = try AutoMixEntry.decode(gzipped: hex(vectorA))
        XCTAssertEqual(entry, AutoMixEntry(joinFrames: 1323, resumeFrame: 352800, outStart: 180.0))
    }

    func testEntryWithFileName() throws {
        let entry = try AutoMixEntry.decode(gzipped: hex(vectorB))
        XCTAssertEqual(entry, AutoMixEntry(joinFrames: 1323, resumeFrame: 352800, outStart: 180.0))
    }

    func testShortEntryThrows() {
        XCTAssertThrowsError(try AutoMixEntry.decode(gzipped: hex(vectorC))) { error in
            XCTAssertEqual(error as? AutoMixWireError, .tooShort)
        }
    }

    func testPlainTextIsNotGzip() {
        XCTAssertThrowsError(try Gzip.inflate(Data("hello".utf8))) { error in
            XCTAssertEqual(error as? AutoMixWireError, .notGzip)
        }
    }

    // MARK: splice

    private let entry1 = AutoMixEntry(joinFrames: 1323, resumeFrame: 352800, outStart: 180.0)

    func testSpliceExample1() throws {
        let s = try XCTUnwrap(BlendSplice.make(entry: entry1, renderFrames: 441000, rate: 44100,
                                               outgoingDuration: 200, incomingDuration: 240))
        XCTAssertEqual(s.outgoingEnd, 180.25, accuracy: 1e-9)
        XCTAssertEqual(s.fromFrame, 11025)
        XCTAssertEqual(s.toFrame, 440339)
        XCTAssertEqual(s.incomingFrom, 353462.0 / 44100.0, accuracy: 1e-9)
        XCTAssertEqual(s.blendSeconds, 429314.0 / 44100.0, accuracy: 1e-9)
        XCTAssertEqual(s.incomingOffset, s.incomingFrom - s.blendSeconds, accuracy: 1e-9)
        XCTAssertEqual(s.rate, 44100)
    }

    func testSpliceExample2() throws {
        let entry = AutoMixEntry(joinFrames: 1440, resumeFrame: 1440007, outStart: 61.5)
        let s = try XCTUnwrap(BlendSplice.make(entry: entry, renderFrames: 960000, rate: 48000,
                                               outgoingDuration: nil, incomingDuration: nil))
        XCTAssertEqual(s.outgoingEnd, 61.75, accuracy: 1e-9)
        XCTAssertEqual(s.fromFrame, 12000)
        XCTAssertEqual(s.toFrame, 959280)
        XCTAssertEqual(s.incomingFrom, 1440727.0 / 48000.0, accuracy: 1e-9)
        XCTAssertEqual(s.blendSeconds, 19.735, accuracy: 1e-9)
        XCTAssertEqual(s.incomingOffset, 10.280145833, accuracy: 1e-6)
    }

    func testSpliceNilWhenOutgoingSongEndsTooSoon() {
        XCTAssertNil(BlendSplice.make(entry: entry1, renderFrames: 441000, rate: 44100,
                                      outgoingDuration: 180.2, incomingDuration: 240))
    }

    func testSpliceNilWhenIncomingSongIsTooShort() {
        XCTAssertNil(BlendSplice.make(entry: entry1, renderFrames: 441000, rate: 44100,
                                      outgoingDuration: 200, incomingDuration: 9.0))
    }

    func testSpliceNilForBadNumbers() {
        XCTAssertNil(BlendSplice.make(entry: entry1, renderFrames: 0, rate: 44100,
                                      outgoingDuration: nil, incomingDuration: nil))
        XCTAssertNil(BlendSplice.make(entry: entry1, renderFrames: 1000, rate: 44100,
                                      outgoingDuration: nil, incomingDuration: nil))
    }

    // MARK: WAV

    private func u32(_ d: Data, _ at: Int) -> UInt32 {
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(d[d.startIndex + at + i]) << UInt32(8 * i) }
        return v
    }

    private func u16(_ d: Data, _ at: Int) -> UInt16 {
        return UInt16(d[d.startIndex + at]) | (UInt16(d[d.startIndex + at + 1]) << 8)
    }

    private func tag(_ d: Data, _ at: Int) -> String {
        return String(decoding: d[(d.startIndex + at)..<(d.startIndex + at + 4)], as: UTF8.self)
    }

    func testWavHeaderAndData() {
        let pcm = Data((0..<32).map { UInt8($0) })
        let wav = BlendWAV.make(pcm: pcm, rate: 44100, fromFrame: 1, toFrame: 3)
        XCTAssertEqual(wav.count, 56 + 16)
        XCTAssertEqual(tag(wav, 0), "RIFF")
        XCTAssertEqual(Int(u32(wav, 4)), wav.count - 8)
        XCTAssertEqual(tag(wav, 8), "WAVE")
        XCTAssertEqual(tag(wav, 12), "fmt ")
        XCTAssertEqual(u32(wav, 16), 16)
        XCTAssertEqual(u16(wav, 20), 3)
        XCTAssertEqual(u16(wav, 22), 2)
        XCTAssertEqual(u32(wav, 24), 44100)
        XCTAssertEqual(u32(wav, 28), 44100 * 8)
        XCTAssertEqual(u16(wav, 32), 8)
        XCTAssertEqual(u16(wav, 34), 32)
        XCTAssertEqual(tag(wav, 36), "fact")
        XCTAssertEqual(u32(wav, 40), 4)
        XCTAssertEqual(u32(wav, 44), 2)
        XCTAssertEqual(tag(wav, 48), "data")
        XCTAssertEqual(u32(wav, 52), 16)
        XCTAssertEqual(Array(wav[56...]), Array(pcm[8..<24]))
    }

    func testWavRangeIsClamped() {
        let pcm = Data((0..<32).map { UInt8($0) })
        let wav = BlendWAV.make(pcm: pcm, rate: 48000, fromFrame: 3, toFrame: 99)
        XCTAssertEqual(wav.count, 56 + 8)
        XCTAssertEqual(u32(wav, 44), 1)
        XCTAssertEqual(Array(wav[56...]), Array(pcm[24..<32]))
    }

    func testWavEmptyRangeIsHeaderOnly() {
        let pcm = Data((0..<32).map { UInt8($0) })
        let wav = BlendWAV.make(pcm: pcm, rate: 48000, fromFrame: 5, toFrame: 2)
        XCTAssertEqual(wav.count, 56)
        XCTAssertEqual(u32(wav, 44), 0)
        XCTAssertEqual(u32(wav, 52), 0)
    }
}
