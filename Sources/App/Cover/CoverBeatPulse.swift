import SwiftUI

// The cover grows 2.5% and settles back on each beat of the song's tempo (scale only, so the layout never changes).
// The beat comes from the song's bpm and the play position. The timeline is paused (no redraws) whenever the
// pulse is off, the music is paused, the song has no bpm, Low Power Mode is on or Reduce Motion is on.
struct CoverBeatPulse: ViewModifier {
    let enabled: Bool
    let bpm: Double?
    var anchor: UnitPoint = .center

    @EnvironmentObject private var player: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var active: Bool {
        guard enabled, player.isPlaying, !reduceMotion, !lowPower, let bpm = bpm else { return false }
        return bpm > 0 && bpm.isFinite
    }

    func body(content: Content) -> some View {
        // The timeline stays in place (so the cover is never rebuilt) but is paused when not active.
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active)) { _ in
            content.scaleEffect(scale(), anchor: anchor)
                .accessibilityHidden(true)   // the pulse is only decoration
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: RunLoop.main)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func scale() -> CGFloat {
        guard active, let bpm = bpm else { return 1 }
        let beats = player.elapsed() * bpm / 60
        return CGFloat(Self.scale(atBeatPhase: beats - beats.rounded(.down)))
    }

    // phase 0...1 inside one beat: up to 1.025 and back to 1.0 in the first third, then rest.
    static func scale(atBeatPhase phase: Double) -> Double {
        let part = 0.35
        guard phase < part else { return 1 }
        return 1 + 0.025 * sin(Double.pi * phase / part)
    }
}
