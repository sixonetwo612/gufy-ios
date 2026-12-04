import Foundation

// Builds a small WAV file in memory (16-bit PCM, mono, 44100 Hz).
enum ToneMaker {
    static let sampleRate = 44100

    // Returns the bytes of a WAV file holding a soft sine tone.
    // A short fade in and out stops the loop from clicking.
    // `leadSilence` and `trailSilence` (seconds) are exact zeros at the start and end; the tone fills the middle.
    static func wavData(frequency: Double, seconds: Double, sampleRate: Int = ToneMaker.sampleRate,
                        leadSilence: Double = 0, trailSilence: Double = 0) -> Data {
        let sampleCount = Int(seconds * Double(sampleRate))
        let fadeCount = min(Int(0.05 * Double(sampleRate)), sampleCount / 2)
        let amplitude = 0.3 * 32767.0

        // Plain byte array filled by index: much faster than appending to Data one byte at a
        // time (that took many seconds for a 3-minute fake song in a debug build).
        var bytes = [UInt8](repeating: 0, count: sampleCount * 2)
        let step = 2.0 * Double.pi * frequency / Double(sampleRate)
        let leadCount = min(max(0, Int(leadSilence * Double(sampleRate))), sampleCount)
        let toneEnd = max(leadCount, sampleCount - max(0, Int(trailSilence * Double(sampleRate))))
        for i in 0..<sampleCount {
            if i < leadCount || i >= toneEnd { continue }   // stays zero
            var value = sin(step * Double(i)) * amplitude
            // Fade in at the start, fade out at the end.
            if fadeCount > 0 {
                if i < fadeCount {
                    value *= Double(i) / Double(fadeCount)
                } else if i >= sampleCount - fadeCount {
                    value *= Double(sampleCount - 1 - i) / Double(fadeCount)
                }
            }
            let sample = UInt16(bitPattern: Int16(max(-32768.0, min(32767.0, value.rounded()))))
            bytes[2 * i] = UInt8(sample & 0xFF)
            bytes[2 * i + 1] = UInt8(sample >> 8)
        }
        let pcm = Data(bytes)

        let dataSize = UInt32(pcm.count)
        var wav = Data()
        wav.append(contentsOf: Array("RIFF".utf8))
        appendUInt32(&wav, 36 + dataSize)
        wav.append(contentsOf: Array("WAVE".utf8))
        wav.append(contentsOf: Array("fmt ".utf8))
        appendUInt32(&wav, 16)                       // size of the fmt block
        appendUInt16(&wav, 1)                        // 1 = plain PCM
        appendUInt16(&wav, 1)                        // 1 channel (mono)
        appendUInt32(&wav, UInt32(sampleRate))       // samples per second
        appendUInt32(&wav, UInt32(sampleRate * 2))   // bytes per second
        appendUInt16(&wav, 2)                        // bytes per sample frame
        appendUInt16(&wav, 16)                       // bits per sample
        wav.append(contentsOf: Array("data".utf8))
        appendUInt32(&wav, dataSize)
        wav.append(pcm)
        return wav
    }

    // WAV files store numbers with the small end first (little-endian).
    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
