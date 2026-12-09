import AVFoundation
import Synchronization

// Batch 9b: the hand-over between the settings and the EQ tap's crossfeed stage. The main thread writes the
// wanted amount (Float bits, 0 = off); the audio thread only reads it (nothing waits).
let crossfeedAmountBits = Atomic<UInt32>(Float(0).bitPattern)

// Works out the wanted crossfeed amount from the three settings and the audio output, at events only:
// app start, a settings change, an output change (headphones in or out). Never a timer.
@MainActor
enum CrossfeedAudio {
    private static var observers: [NSObjectProtocol] = []
    private static let headphonePorts: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]

    static func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { refresh() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { refresh() }
        })
        refresh()
    }

    static func refresh() {
        let defaults = UserDefaults.standard
        let on = defaults.object(forKey: Batch9Keys.crossfeed) as? Bool ?? Batch9Keys.crossfeedDefault
        let strength = defaults.object(forKey: Batch9Keys.crossfeedStrength) as? Double ?? Batch9Keys.crossfeedStrengthDefault
        let headphonesOnly = defaults.object(forKey: Batch9Keys.crossfeedHeadphonesOnly) as? Bool
            ?? Batch9Keys.crossfeedHeadphonesOnlyDefault
        let onHeadphones = AVAudioSession.sharedInstance().currentRoute.outputs.contains { headphonePorts.contains($0.portType) }
        let amount = CrossfeedMath.wantedAmount(on: on, strength: strength, headphonesOnly: headphonesOnly,
                                                onHeadphones: onHeadphones)
        crossfeedAmountBits.store(amount.bitPattern, ordering: .relaxed)
    }
}
