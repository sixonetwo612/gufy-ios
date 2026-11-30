import Foundation
import AVFoundation
import MediaPlayer

// Plays a looping test tone, keeps going on the lock screen,
// and answers the lock-screen buttons.
final class TonePlayer: ObservableObject {
    @Published var isPlaying = false

    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var observers: [NSObjectProtocol] = []

    init() {
        setUpRemoteCommands()
        setUpNotifications()
        Log.shared.write("app started")
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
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
        updateNowPlaying()
        Log.shared.write("play")
    }

    func pause() {
        queuePlayer?.pause()
        isPlaying = false
        updateNowPlaying()
        Log.shared.write("pause")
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

    private func updateNowPlaying() {
        let elapsed = queuePlayer?.currentTime().seconds ?? 0
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = "Gufy test tone"
        info[MPMediaItemPropertyArtist] = "Gufy"
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed.isFinite ? elapsed : 0
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Log.shared.write("remote: play")
            DispatchQueue.main.async { self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Log.shared.write("remote: pause")
            DispatchQueue.main.async { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Log.shared.write("remote: toggle")
            DispatchQueue.main.async { self?.toggle() }
            return .success
        }
    }

    private func setUpNotifications() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        // Phone call, alarm, other app taking over the audio.
        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            guard let self = self else { return }
            let info = note.userInfo
            let typeValue = info?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            let type = AVAudioSession.InterruptionType(rawValue: typeValue)
            if type == .began {
                Log.shared.write("interruption began")
                self.pause()
            } else if type == .ended {
                let optionValue = info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: optionValue)
                let shouldResume = options.contains(.shouldResume)
                Log.shared.write("interruption ended, shouldResume=\(shouldResume)")
                if shouldResume { self.play() }
            }
        }

        // Headphones unplugged: pause.
        let route = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] note in
            let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
            Log.shared.write("route change, reason=\(reasonValue)")
            if reason == .oldDeviceUnavailable {
                self?.pause()
            }
        }

        observers = [interruption, route]
    }
}
