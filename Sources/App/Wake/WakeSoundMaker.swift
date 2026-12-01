import Foundation
import AVFoundation

// Makes the wake-up alarm's sound: a short clip (under 30 seconds) of the person's own music,
// with a soft fade in and out. The system plays files from Library/Sounds as alarm sounds.
// It runs once when an alarm is saved, never in the background, and does the heavy work off
// the main thread. Nothing personal (song names) is written to the log.
@MainActor
final class WakeSoundMaker {
    private let app: AppModel
    private let mixes: MixesModel
    private let cache = SongCache(folder: SongCache.defaultFolder())

    init(app: AppModel, mixes: MixesModel) {
        self.app = app
        self.mixes = mixes
    }

    // The folder the system looks in for custom alarm sounds.
    nonisolated static func soundsFolder() -> URL {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return library.appendingPathComponent("Sounds", isDirectory: true)
    }

    // Makes the clip for this alarm and returns its file name, or nil when it could not be made
    // (the alarm then uses the standard sound). The demo has no real songs, so it returns nil.
    func makeClip(for alarm: WakeAlarm) async -> String? {
        guard !app.isFake else { return nil }
        guard let track = await pickSong(for: alarm.source), let source = songSource(for: track) else {
            Log.shared.write("alarm clip: no song found")
            return nil
        }
        let name = WakeAlarmRules.soundFileName(for: alarm.id)
        let cache = cache
        let existing = existingFile(for: track)
        return await Task.detached(priority: .utility) { () -> String? in
            do {
                let songFile: URL
                if let existing = existing {
                    songFile = existing
                } else {
                    songFile = try await cache.fetch(source)
                }
                try WakeSoundMaker.writeClip(from: songFile, name: name)
                Log.shared.write("alarm clip made")
                return name
            } catch {
                Log.shared.write("alarm clip failed")
                return nil
            }
        }.value
    }

    // MARK: picking the song

    private func pickSong(for source: WakeSource) async -> Track? {
        var songs: [Track] = []
        switch source {
        case .topMix:
            await mixes.ensureLoaded()
            if let first = mixes.mixes.first { songs = mixes.tracks(of: first) }
        case .mix(let id):
            await mixes.ensureLoaded()
            if let found = mixes.mixes.first(where: { $0.id == id }) { songs = mixes.tracks(of: found) }
        case .playlist(let key):
            songs = app.index.playlists.first(where: { $0.key == key })?.tracks ?? []
        case .shuffleAll:
            let all = app.index.tracks
            return all.filter { WakeSoundMaker.isLongEnough($0) }.randomElement() ?? all.randomElement()
        }
        // The first song, but a song of 40 seconds or more is better than a tiny one.
        return songs.first(where: { WakeSoundMaker.isLongEnough($0) }) ?? songs.first
    }

    nonisolated private static func isLongEnough(_ track: Track) -> Bool {
        return (track.durationMs ?? 0) >= 40_000
    }

    // MARK: getting the song file (the same cache the player uses)

    private func variantNow() -> PlaybackVariant {
        return PlaybackQuality.saved().variant(on: app.network.state)
    }

    private func songSource(for track: Track) -> PlaybackSource? {
        guard let server = app.server else { return nil }
        return PlaybackSource.make(server: server, track: track, variant: variantNow(), clientID: app.plexClientID)
    }

    // The song's file when the player already has it (either version).
    private func existingFile(for track: Track) -> URL? {
        guard let server = app.server else { return nil }
        let variants: [PlaybackVariant] = [.original, .transcode(kbps: PlaybackQuality.smallerKbps)]
        for variant in variants {
            if let source = PlaybackSource.make(server: server, track: track, variant: variant,
                                                clientID: app.plexClientID),
               let file = cache.existingFile(for: source) {
                return file
            }
        }
        return nil
    }

    // MARK: cutting the clip

    enum ClipError: Error { case empty }

    // Reads the song, cuts the clip, fades it and writes Library/Sounds/<name> as 16-bit CAF.
    nonisolated static func writeClip(from songFile: URL, name: String) throws {
        let input = try AVAudioFile(forReading: songFile)
        let rate = input.processingFormat.sampleRate
        guard rate > 0, input.length > 0 else { throw ClipError.empty }
        let duration = Double(input.length) / rate
        let start = WakeAlarmMath.clipStart(durationSeconds: duration)
        let length = WakeAlarmMath.clipLength(durationSeconds: duration, start: start)
        let startFrame = AVAudioFramePosition(start * rate)
        let totalFrames = min(AVAudioFramePosition(length * rate), input.length - startFrame)
        guard totalFrames > 0 else { throw ClipError.empty }
        input.framePosition = startFrame

        let channels = min(2, Int(input.processingFormat.channelCount))
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate,
                                            channels: AVAudioChannelCount(channels), interleaved: false) else {
            throw ClipError.empty
        }
        let folder = soundsFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Write to a temporary file first, so a half-made clip is never used.
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("wake-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: temp) }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let output = try AVAudioFile(forWriting: temp, settings: settings,
                                     commonFormat: .pcmFormatFloat32, interleaved: false)

        let chunk: AVAudioFrameCount = 16_384
        guard let inBuffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: chunk),
              let outBuffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: chunk) else {
            throw ClipError.empty
        }
        var done: AVAudioFramePosition = 0
        while done < totalFrames {
            let want = AVAudioFrameCount(min(AVAudioFramePosition(chunk), totalFrames - done))
            try input.read(into: inBuffer, frameCount: want)
            let got = Int(inBuffer.frameLength)
            if got == 0 { break }
            guard let from = inBuffer.floatChannelData, let to = outBuffer.floatChannelData else { break }
            for i in 0..<got {
                let t = Double(done + AVAudioFramePosition(i)) / rate
                let gain = WakeAlarmMath.fadeGain(at: t, length: length)
                for channel in 0..<channels {
                    to[channel][i] = from[channel][i] * gain
                }
            }
            outBuffer.frameLength = AVAudioFrameCount(got)
            try output.write(from: outBuffer)
            done += AVAudioFramePosition(got)
        }

        let final = folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: final)
        try FileManager.default.moveItem(at: temp, to: final)
    }
}
