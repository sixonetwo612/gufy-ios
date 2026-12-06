import Foundation
import AVFoundation

// One song as the blend maker sees it.
struct BlendSong {
    // A stable name for the song's file (the cache name of its Original), used to remember its hash.
    let identity: String
    // The song's file on disk.
    let file: URL
    // True when `file` is the Original (Wi-Fi) download, so its bytes match the server's copy.
    let isOriginal: Bool
    // Length in seconds (from the library listing).
    let duration: Double
    // Finds the song's Plex file path, so the server can be asked for its hash when the phone
    // cannot work it out (only a transcode is cached). nil in tests and the fake player.
    var filePath: (@Sendable () async -> String?)? = nil
}

// A finished blend: where to cut, and the audio to play in the middle (a WAV file).
struct MadeBlend {
    let splice: BlendSplice
    let file: URL
    // The plain song audio at both edges, for lining the joins up with this phone's decode (nil = no alignment).
    var edges: BlendEdges? = nil
}

// Something that can make a blend between two songs. The real one asks the Gufy server;
// the fake one (used by the UI test) makes a short tone at once.
protocol BlendMaker {
    // `options` are the blend options for the chosen style. `position` is the playhead in the outgoing song now, in seconds.
    func make(out: BlendSong, in incoming: BlendSong, position: Double, options: AutoMixOptions) async throws -> MadeBlend
    // The same, with an explicit "earliest second the blend may start" ("Mix into this now").
    // nil = the usual rule (AutoMixRules.earliest). Makers that do not care can leave the default.
    func make(out: BlendSong, in incoming: BlendSong, position: Double, earliest: Double?, options: AutoMixOptions) async throws -> MadeBlend
    // Asks the server to start analysing these songs now. Never throws and never waits for the
    // analysis to finish, so a blend asked for later finds the songs already done.
    func warm(_ songs: [BlendSong]) async
}

extension BlendMaker {
    func make(out: BlendSong, in incoming: BlendSong, position: Double, earliest: Double?, options: AutoMixOptions) async throws -> MadeBlend {
        return try await make(out: out, in: incoming, position: position, options: options)
    }
}

// Why a blend could not be made. The names go to the log (never a hash, song or address).
enum BlendError: Error, Equatable {
    case noOriginal        // no cached Original to name the song by
    case notOnServer       // the server does not have the song and the phone cannot upload it
    case analysisFailed    // the server could not analyse a song
    case renderFailed      // the server could not make the blend
    case unplayable        // the server's numbers cannot be played
    case tookTooLong       // gave up waiting

    var logName: String {
        switch self {
        case .noOriginal: return "no original"
        case .notOnServer: return "not on server"
        case .analysisFailed: return "analysis failed"
        case .renderFailed: return "render failed"
        case .unplayable: return "unplayable"
        case .tookTooLong: return "too slow"
        }
    }
}

// The blend WAV files live in Caches/blends. Old ones are removed whenever a new one is written.
enum BlendFiles {
    static var folder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("blends", isDirectory: true)
    }

    // Saves a WAV and returns its address. Blend files older than half an hour are deleted.
    static func write(_ wav: Data) throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        removeOld(olderThan: 30 * 60)
        let url = folder.appendingPathComponent(UUID().uuidString + ".wav")
        try wav.write(to: url, options: .atomic)
        return url
    }

    // Deletes every blend file that is not lined up or playing. Returns how many are kept because they are in use.
    @discardableResult
    static func clearUnused() -> Int {
        let manager = FileManager.default
        var kept = 0
        for file in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            if BlendFileGuard.isHeld(file) { kept += 1; continue }
            try? manager.removeItem(at: file)
        }
        return kept
    }

    static func removeOld(olderThan seconds: TimeInterval) {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            // A blend that is lined up or playing is never removed.
            if BlendFileGuard.isHeld(file) { continue }
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date = date, Date().timeIntervalSince(date) > seconds {
                try? manager.removeItem(at: file)
            }
        }
    }
}

// Builds the one item that plays the blend and then the rest of the incoming song.
enum BlendComposition {
    struct Failure: Error {}

    // One audio track: the blend file first, then the incoming song from `splice.incomingFrom` to its end.
    @MainActor
    static func make(blend: URL, incoming: URL, splice: BlendSplice) async throws -> AVMutableComposition {
        let blendAsset = AVURLAsset(url: blend)
        let songAsset = AVURLAsset(url: incoming)
        guard let blendTrack = try await blendAsset.loadTracks(withMediaType: .audio).first,
              let songTrack = try await songAsset.loadTracks(withMediaType: .audio).first else {
            throw Failure()
        }
        let blendLength = try await blendAsset.load(.duration)
        let songLength = try await songAsset.load(.duration)

        let scale: CMTimeScale = 48000
        let blendSeconds = splice.blendSeconds
        // Use the shorter of what the file holds and what the numbers say, so the join stays exact.
        let playBlend = min(blendLength.seconds, blendSeconds)
        guard playBlend > 0.5, songLength.seconds > splice.incomingFrom + 1 else { throw Failure() }

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio,
                                                      preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Failure()
        }
        try track.insertTimeRange(CMTimeRange(start: .zero, duration: CMTime(seconds: playBlend, preferredTimescale: scale)),
                                  of: blendTrack, at: .zero)
        let from = CMTime(seconds: splice.incomingFrom, preferredTimescale: scale)
        let rest = CMTime(seconds: songLength.seconds - splice.incomingFrom, preferredTimescale: scale)
        try track.insertTimeRange(CMTimeRange(start: from, duration: rest), of: songTrack,
                                  at: CMTime(seconds: blendSeconds, preferredTimescale: scale))
        return composition
    }
}
