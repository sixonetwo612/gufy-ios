import Foundation
import AVFoundation

// A looping test tone for the Settings screen (checks that sound works).
// The lock screen, calls and headphones are handled by PlayerModel, not here.
final class TonePlayer: ObservableObject {
    @Published var isPlaying = false

    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?

    init() {
        Log.shared.write("app started")
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
        } catch {
            Log.shared.write("audio session error: \(error)")
        }
        prepareIfNeeded()
        queuePlayer?.play()
        isPlaying = true
        Log.shared.write("play test tone")
    }

    func pause() {
        queuePlayer?.pause()
        isPlaying = false
        Log.shared.write("pause test tone")
    }

    // Write the tone file once and set up the looping player.
    private func prepareIfNeeded() {
        if queuePlayer != nil { return }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = caches.appendingPathComponent("tone.wav")
        do {
            try ToneMaker.wavData(frequency: 220, seconds: 4).write(to: url)
        } catch {
            Log.shared.write("could not write tone: \(error)")
        }
        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer()
        player.volume = 0.3
        looper = AVPlayerLooper(player: player, templateItem: item)
        queuePlayer = player
    }
}
