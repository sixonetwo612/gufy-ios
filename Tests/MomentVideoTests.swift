import XCTest
import AVFoundation
import UIKit
@testable import GufyPlayer

// Batch 9d (B3): a moment video has one picture track, one sound track and the moment's length.
final class MomentVideoTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("MomentVideoTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // 20 s of a 440 Hz mono tone as a float CAF file.
    private func makeTone() throws -> URL {
        let url = folder.appendingPathComponent("tone.caf")
        let rate = 44_100.0
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate,
                                       AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32,
                                       AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = Int(20 * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        for n in 0..<frames { buffer.floatChannelData![0][n] = 0.5 * Float(sin(2 * Double.pi * 440 * Double(n) / rate)) }
        try file.write(from: buffer)
        return url
    }

    private func plainCover() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        }
    }

    func testMakesAVideoWithPictureAndSound() async throws {
        let tone = try makeTone()
        let moment = Moment(id: "1", trackKey: "k", title: "Test song", artist: "Test artist", album: "Album",
                            albumKey: "a", start: 2, length: 15, created: 0)
        let output = try await MomentVideoMaker.make(moment: moment, audio: tone, cover: plainCover())
        defer { try? FileManager.default.removeItem(at: output) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        let asset = AVURLAsset(url: output)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, 15, accuracy: 0.5)
    }
}
