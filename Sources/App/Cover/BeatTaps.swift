import SwiftUI
import UIKit
import AVFoundation

// "Feel the beat": while `on`, the phone taps along with the kick drum.
// Sets `on` back to false by itself when the app goes to the background.
// It runs only while it is on, music plays, the app is in front, Low Power Mode is off and the sound
// is not going over AirPlay. Otherwise there is no timer or task, and the audio meter is not asked for.
struct BeatTaps: ViewModifier {
    @Binding var on: Bool
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var runner = BeatRunner()
    // Read when "Feel the beat" is turned on and when they change, not on every redraw.
    @State private var lowPower = false
    @State private var airPlay = false

    private var active: Bool {
        BeatTapRule.shouldRun(on: on, playing: player.isPlaying, inFront: scenePhase == .active,
                              lowPower: lowPower, airPlay: airPlay)
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: on) { _, now in
                guard now else { return }
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                airPlay = BeatTaps.onAirPlay()
            }
            .onChange(of: active, initial: true) { _, now in
                if now { runner.start() } else { runner.stop() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { on = false }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
                .receive(on: RunLoop.main)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .receive(on: RunLoop.main)) { _ in
                airPlay = BeatTaps.onAirPlay()
            }
            .onDisappear { runner.stop() }
    }

    // True when the sound goes out over AirPlay.
    static func onAirPlay() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }
}

// Polls the audio levels about 30 times a second and taps on each kick. Exists as a task only while started.
@MainActor
final class BeatRunner {
    private let viewerID = UUID()
    private var task: Task<Void, Never>?
    private var detector = EdgeKickDetector()
    private lazy var generator = UIImpactFeedbackGenerator(style: .medium)
    private var lastTick: UInt32?
    private var lastSeenAt: Double?
    private var lastTapAt: Double?

    func start() {
        guard task == nil else { return }
        EdgeAudio.setVisible(viewerID, true)
        detector.reset()
        lastTick = nil
        lastSeenAt = nil
        generator.prepare()
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        EdgeAudio.setVisible(viewerID, false)
    }

    // New levels only count when the audio tick has changed; the detector hears each set once.
    private func poll() {
        let latest = EdgeAudio.latest()
        guard latest.tick != lastTick else { return }
        lastTick = latest.tick
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(now - (lastSeenAt ?? now - 1.0 / 30.0))
        lastSeenAt = now
        let kick = detector.hear(bass: EdgeKickDetector.bass(latest.levels), dt: dt)
        if kick && BeatTapRule.mayTap(now: now, last: lastTapAt) {
            lastTapAt = now
            generator.impactOccurred()
            generator.prepare()
        }
    }
}
