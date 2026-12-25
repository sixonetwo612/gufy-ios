import Foundation
import AVFoundation

// Reads a stretch of a song as one channel (the channels' average) at the file's own rate, with no
// resampling. Karaoke uses it to line the voice up with the song the way this phone decodes it.
// Runs off the main thread (it blocks while it reads).
enum SongReader {
    struct Piece {
        let samples: [Float]
        let rate: Int
    }

    // Frames read before the wanted ones and thrown away: after a jump into an MP3 or AAC file the first packets
    // do not decode right, because they lean on the ones before them.
    private static let leadIn = 8192

    // `frames` frames starting at song frame `start`. Nil when the file cannot be read or is too short.
    static func mono(file: URL, start: Int, frames: Int) async -> Piece? {
        guard start >= 0, frames > 0 else { return nil }
        // Precise timing, as the player opens the file: without it a seek into some files lands beside the spot.
        let asset = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let descriptions = try? await track.load(.formatDescriptions),
              let description = descriptions.first,
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else { return nil }
        let rate = Int(basic.mSampleRate)
        let channels = max(Int(basic.mChannelsPerFrame), 1)
        guard rate > 0 else { return nil }
        return await Task.detached(priority: .utility) { () -> Piece? in
            guard let reader = try? AVAssetReader(asset: asset) else { return nil }
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: channels,
            ]
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { return nil }
            reader.add(output)
            let from = max(0, start - leadIn)
            reader.timeRange = CMTimeRange(start: CMTime(value: CMTimeValue(from), timescale: CMTimeScale(rate)),
                                           duration: CMTime(value: CMTimeValue(start - from + frames),
                                                            timescale: CMTimeScale(rate)))
            guard reader.startReading() else { return nil }
            var out = [Float]()
            out.reserveCapacity(frames)
            var scratch = [Float]()
            var skip: Int?   // frames still to pass over before `start`
            while out.count < frames, let buffer = output.copyNextSampleBuffer() {
                guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                let bytes = CMBlockBufferGetDataLength(block)
                let count = bytes / MemoryLayout<Float>.size
                if count == 0 { continue }
                if scratch.count < count { scratch = [Float](repeating: 0, count: count) }
                let copied = scratch.withUnsafeMutableBytes { raw -> Bool in
                    guard let base = raw.baseAddress else { return false }
                    return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: base) == kCMBlockBufferNoErr
                }
                if !copied { continue }
                let n = count / channels
                if skip == nil {
                    // The first buffer says which frame it starts at. Later than asked: the gap is silence.
                    let time = CMSampleBufferGetPresentationTimeStamp(buffer)
                    let first = time.isNumeric ? Int((time.seconds * Double(rate)).rounded()) : from
                    if first > start { out.append(contentsOf: repeatElement(0, count: min(first - start, frames))) }
                    skip = max(start - first, 0)
                }
                var i = min(skip ?? 0, n)
                skip = (skip ?? 0) - i
                while i < n && out.count < frames {
                    var sum: Float = 0
                    var c = 0
                    while c < channels { sum += scratch[i * channels + c]; c += 1 }
                    out.append(sum / Float(channels))
                    i += 1
                }
            }
            reader.cancelReading()
            return out.count == frames ? Piece(samples: out, rate: rate) : nil
        }.value
    }
}
