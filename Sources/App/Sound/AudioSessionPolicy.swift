import AVFoundation

// Batch 9e: one place that picks the audio session category. Normally .playback; while Sing and
// record is recording, .playAndRecord (built-in or wired mic; Bluetooth headphones stay A2DP for
// sound, and the speaker, not the earpiece, plays when nothing is plugged in).
// SingRecordModel sets `recording` and calls apply(); PlayerModel uses setCategory() wherever it
// used to call setCategory(.playback) itself.
@MainActor
enum AudioSessionPolicy {
    static var recording = false
    // Goes up every time apply() changes the category, so the player knows to set its own again.
    static private(set) var generation = 0

    static func setCategory(_ session: AVAudioSession = .sharedInstance()) throws {
        if recording {
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker])
        } else {
            try session.setCategory(.playback)
        }
    }

    // Switch to the current category now and keep the session active (music keeps playing).
    static func apply() {
        generation += 1
        do {
            let session = AVAudioSession.sharedInstance()
            try setCategory(session)
            try session.setActive(true)
        } catch {
            Log.shared.write("audio session policy error \((error as NSError).code)")
        }
    }
}
