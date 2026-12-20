import XCTest
import AVFoundation
import Accelerate
@testable import GufyPlayer

// SongReader must give exactly the frames the player plays at that spot. The player opens a file with exact
// timing on and plays it from the start, so that decode is the truth here; every stretch SongReader reads
// is searched for in it. Karaoke lines the voice up with these stretches: a wrong place means no karaoke.
final class SongReaderTests: XCTestCase {
    private func resource(_ name: String, _ ext: String) throws -> URL {
        let bundle = Bundle(for: SongReaderTests.self)
        if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        if let all = bundle.urls(forResourcesWithExtension: ext, subdirectory: nil),
           let url = all.first(where: { $0.deletingPathExtension().lastPathComponent == name }) { return url }
        throw XCTSkip("missing resource \(name).\(ext)")
    }

    // The whole file as one channel, decoded from the start the way the player opens it.
    private func wholeSong(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let found = try await asset.loadTracks(withMediaType: .audio).first
        let track = try XCTUnwrap(found)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 44100,
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var out: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            var part = [Float](repeating: 0, count: bytes / 4)
            let status = part.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, kCMBlockBufferNoErr)
            out += part
        }
        return out
    }

    // Where `piece` really sits in `song`, as frames after `start` (nil: not within `reach` frames).
    private func offset(of piece: [Float], in song: [Float], start: Int, reach: Int = 12_000) -> Int? {
        let n = min(piece.count, 8192)
        let lo = max(0, start - reach), hi = min(song.count - n, start + reach)
        guard n > 0, hi >= lo else { return nil }
        var energy: Float = 0
        vDSP_svesq(piece, 1, &energy, vDSP_Length(n))
        var best = -Float.greatestFiniteMagnitude
        var bestAt = lo
        song.withUnsafeBufferPointer { s in
            for at in lo...hi {
                var dot: Float = 0
                var power: Float = 0
                vDSP_dotpr(s.baseAddress! + at, 1, piece, 1, &dot, vDSP_Length(n))
                vDSP_svesq(s.baseAddress! + at, 1, &power, vDSP_Length(n))
                let score = 2 * dot - power
                if score > best { best = score; bestAt = at }
            }
        }
        return best >= 0.9 * energy ? bestAt - start : nil
    }

    // A stereo FLAC whose loudness changes a lot, so equal times take very different numbers of bytes
    // (a place guessed from the file size alone is then far off, as in real music).
    private func makeFLAC(seconds: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("songreader-\(UUID().uuidString).flac")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: 44100,
                                       AVNumberOfChannelsKey: 2, AVEncoderBitDepthHintKey: 16]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        var seed: UInt32 = 12345
        for second in 0..<seconds {
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44100)!
            buffer.frameLength = 44100
            let shift: Int32 = [20, 26, 18, 24][(second / 5) % 4]
            let samples = buffer.int16ChannelData![0]
            for i in 0..<88200 {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                samples[i] = Int16(truncatingIfNeeded: Int32(bitPattern: seed) >> shift)
            }
            try file.write(from: buffer)
        }
        return url
    }

    private func check(_ label: String, _ url: URL, seconds: [Double]) async throws {
        let song = try await wholeSong(url)
        for at in seconds {
            let start = Int(at * 44100)
            let piece = await SongReader.mono(file: url, start: start, frames: 16_384)
            let found = piece.flatMap { offset(of: $0.samples, in: song, start: start) }
            print("SONGREADER|file=\(label)|at=\(at)|read=\(piece != nil)|offset=\(found.map(String.init) ?? "nowhere")")
            XCTAssertEqual(found, 0, "\(label) at \(at) s")
        }
    }

    func testFLAC() async throws {
        let made = try makeFLAC(seconds: 60)
        defer { try? FileManager.default.removeItem(at: made) }
        try await check("flac_made", made, seconds: [3.3, 18.1, 28.02, 31.7, 47.9])
        try await check("flac", try resource("decodetiming_flac", "flac"), seconds: [2.1, 6.3, 14.2])
    }

    func testMP3() async throws {
        for name in ["cbr", "vbr", "pipe", "xing"] {
            try await check("mp3_\(name)", try resource("decodetiming_mp3_\(name)", "mp3"), seconds: [2.1, 6.3, 14.2])
        }
    }

    func testM4A() async throws {
        try await check("m4a", try resource("decodetiming_m4a", "m4a"), seconds: [2.1, 6.3, 14.2])
    }
}
