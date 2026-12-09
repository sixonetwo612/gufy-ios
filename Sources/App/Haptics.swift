import SwiftUI
import UIKit

// Batch 8: one place for the small taps the buttons give, so Settings > Now Playing > "Haptics on buttons"
// (Batch8Keys.controlHaptics, default on) turns them all off. Beat taps (Cover/BeatTaps.swift) are a
// feature of their own with their own switch and do not go through here.
enum Haptics {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: Batch8Keys.controlHaptics) as? Bool ?? Batch8Keys.controlHapticsDefault
    }

    // A light tap from code (not a view), e.g. after a shake. Nothing when the option is off.
    @MainActor static func lightTap() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

// `.sensoryFeedback` that honours the option: no feedback when it is off.
private struct ControlHaptic<T: Equatable>: ViewModifier {
    @AppStorage(Batch8Keys.controlHaptics) private var on = Batch8Keys.controlHapticsDefault
    let feedback: SensoryFeedback
    let trigger: T

    func body(content: Content) -> some View {
        content.sensoryFeedback(trigger: trigger) { _, _ in on ? feedback : nil }
    }
}

extension View {
    func controlHaptic<T: Equatable>(_ feedback: SensoryFeedback = .impact(weight: .light), trigger: T) -> some View {
        modifier(ControlHaptic(feedback: feedback, trigger: trigger))
    }
}
