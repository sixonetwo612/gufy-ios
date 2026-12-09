import AVFoundation
import Foundation

// Batch 9b (B4): plays the sleep soundbed (generated rain or soft noise) on its own audio engine.
// The audio thread only touches `SoundbedContext`, which is set up before the engine starts.

// Everything the render block needs. A plain class captured once: no locks, no allocation while rendering.
private final class SoundbedContext {
    var noise: SoundbedNoise
    let sampleRate: Double
    let holdSeconds: Double
    var frames: Int = 0     // frames played so far
    init(noise: SoundbedNoise, sampleRate: Double, holdSeconds: Double) {
        self.noise = noise
        self.sampleRate = sampleRate
        self.holdSeconds = holdSeconds
    }

    // Fills every channel with noise times the volume envelope.
    func render(frameCount: Int, buffers: UnsafeMutableAudioBufferListPointer) {
        guard frameCount > 0, let first = buffers.first, let base = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        noise.fill(base, count: frameCount)
        for i in 0..<frameCount {
            let t = Double(frames + i) / sampleRate
            base[i] *= SoundbedMath.level * SoundbedMath.gain(at: t, holdSeconds: holdSeconds)
        }
        frames += frameCount
        // Copy to the other channels (if the buffer is split per channel).
        for b in 1..<max(1, buffers.count) {
            if let dst = buffers[b].mData?.assumingMemoryBound(to: Float.self) { dst.update(from: base, count: frameCount) }
        }
    }
}

@MainActor
final class SoundbedPlayer {
    static let shared = SoundbedPlayer()

    private var engine: AVAudioEngine?
    private var endTask: Task<Void, Never>?
    private var seedCounter: UInt64 = 0
    var isPlaying: Bool { engine != nil }

    // Start with the kind and length from Settings (their defaults when unset).
    func startFromSettings() {
        let d = UserDefaults.standard
        let raw = d.string(forKey: Batch9Keys.soundbedKind) ?? Batch9Keys.soundbedKindDefault
        let minutes = d.object(forKey: Batch9Keys.soundbedMinutes) as? Int ?? Batch9Keys.soundbedMinutesDefault
        start(kind: SoundbedKind(rawValue: raw) ?? .rain, minutes: minutes)
    }

    // Start (or restart cleanly): fade in, hold `minutes`, fade out, then stop by itself.
    func start(kind: SoundbedKind, minutes: Int) {
        stop()
        let hold = Double(max(0, minutes)) * 60
        let engine = AVAudioEngine()
        let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let rate = sampleRate > 0 ? sampleRate : 44_100
        seedCounter &+= 1
        let seed = UInt64(Date().timeIntervalSince1970 * 1000) &+ seedCounter
        let context = SoundbedContext(noise: SoundbedNoise(kind: kind, seed: seed, sampleRate: rate),
                                      sampleRate: rate, holdSeconds: hold)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            context.render(frameCount: Int(frameCount), buffers: UnsafeMutableAudioBufferListPointer(audioBufferList))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            Log.shared.write("soundbed engine error: \(error)")
            return
        }
        self.engine = engine
        Log.shared.write("soundbed start kind=\(kind.rawValue) hold=\(Int(hold))s")
        // One sleep, no polling: tear everything down when the fade-out is over.
        let total = SoundbedMath.totalSeconds(holdSeconds: hold)
        endTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(total))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        endTask?.cancel()
        endTask = nil
        guard let engine = engine else { return }
        engine.stop()
        self.engine = nil
        Log.shared.write("soundbed stop")
    }
}
