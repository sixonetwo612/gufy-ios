import AVFoundation

// Batch 9e: puts a take together with its song into one temporary .m4a (offline, no playback).
// Call it off the main actor. The caller deletes the output when done.
enum TakeRenderer {
    enum RenderError: Error { case noVoice, empty }

    struct Output {
        let url: URL
        let songUsed: Bool   // false = the song could not be read, so only the voice is in the file
    }

    // `song` is the song's file (nil when it is not on this phone).
    static func render(take: Take, voice: URL, song: URL?) throws -> Output {
        // The voice, whole file.
        guard let voiceRead = try? readChannels(url: voice, start: 0, length: nil), !voiceRead.data.isEmpty else {
            throw RenderError.noVoice
        }
        // The song part that was playing during the take; works at the song's own rate.
        var songData: [[Float]] = []
        var rate = voiceRead.rate
        if let song = song, let part = try? readChannels(url: song, start: take.songStart, length: take.length),
           let first = part.data.first, !first.isEmpty {
            songData = part.data
            rate = part.rate
        }
        let songUsed = !songData.isEmpty

        // The voice at that rate, minus the delay of the microphone.
        var voiceData = voiceRead.data.map { resample($0, from: voiceRead.rate, to: rate) }
        let drop = TakeMath.offsetFrames(seconds: take.offset, rate: rate)
        voiceData = voiceData.map { Array($0.dropFirst(drop)) }

        let channelCount = songUsed ? songData.count : voiceData.count
        var mixed: [[Float]] = []
        for c in 0..<channelCount {
            let songChannel = songUsed ? songData[c] : []
            let voiceChannel = voiceData[c % voiceData.count]   // a mono voice goes to every channel
            mixed.append(TakeMath.mix(song: songChannel, voice: voiceChannel,
                                      songGain: TakeMath.defaultSongGain, voiceGain: TakeMath.defaultVoiceGain))
        }
        let total = mixed.map(\.count).max() ?? 0
        guard total > 0 else { throw RenderError.empty }

        // Write it out in pieces.
        let safeTitle = take.title.replacingOccurrences(of: "/", with: "-")
        let out = FileManager.default.temporaryDirectory
            .appendingPathComponent("Take \(take.id.prefix(6)) \(safeTitle).m4a")
        try? FileManager.default.removeItem(at: out)
        let file = try AVAudioFile(forWriting: out, settings: TakeFiles.aacSettings(rate: rate, channels: channelCount),
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        let piece = 16384
        var done = 0
        while done < total {
            try Task.checkCancellation()
            let n = min(piece, total - done)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(n)),
                  let channels = buffer.floatChannelData else { throw RenderError.empty }
            buffer.frameLength = AVAudioFrameCount(n)
            for c in 0..<channelCount {
                for i in 0..<n {
                    channels[c][i] = done + i < mixed[c].count ? mixed[c][done + i] : 0
                }
            }
            try file.write(from: buffer)
            done += n
        }
        return Output(url: out, songUsed: songUsed)
    }

    // The samples of a file, one array per channel. `length` nil = to the end. Short files give less.
    static func readChannels(url: URL, start: Double, length: Double?) throws -> (data: [[Float]], rate: Double) {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let first = AVAudioFramePosition(max(0, start) * rate)
        guard rate > 0, first < file.length else { return ([], rate) }
        file.framePosition = first
        var wanted = AVAudioFrameCount(file.length - first)
        if let length = length { wanted = min(wanted, AVAudioFrameCount(max(0, length) * rate)) }
        guard wanted > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: wanted),
              let channels = buffer.floatChannelData else { return ([], rate) }
        try file.read(into: buffer, frameCount: wanted)
        let count = Int(buffer.frameLength)
        var data: [[Float]] = []
        for c in 0..<Int(buffer.format.channelCount) {
            data.append(Array(UnsafeBufferPointer(start: channels[c], count: count)))
        }
        return (data, rate)
    }

    // Straight-line resampling (good enough for a voice).
    static func resample(_ x: [Float], from: Double, to: Double) -> [Float] {
        guard from != to, from > 0, to > 0, !x.isEmpty else { return x }
        let n = Int(Double(x.count) * to / from)
        let ratio = from / to
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let p = Double(i) * ratio
            let j = Int(p)
            let f = Float(p - Double(j))
            let a = x[min(j, x.count - 1)]
            let b = x[min(j + 1, x.count - 1)]
            out[i] = a + (b - a) * f
        }
        return out
    }
}
