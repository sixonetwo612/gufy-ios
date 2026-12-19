import SwiftUI

// The "still" flag for every screen: true when the Saver look is on or the phone is in Low Power Mode
// (StillRule in Sources/Core/Looks.swift has the rules that must hold while it is true).
//
// How views use it:
//   @Environment(\.stillLook) private var still
//   - blur / Material / glass only when StillRule.mayBlur(still:); else a solid fill.
//   - a repeatForever, an unpaused TimelineView or a CADisplayLink only when
//     StillRule.mayAnimate(still:reduceMotion:playing:sceneActive:thumbnail:).
//   - mark each such effect with `.fxMarker(.blur)` / `.fxMarker(.motion, active: <the bool that runs it>)`
//     so the -FxProbe UI test can prove none is on screen while still.
//
// The root of the app applies `.providesStillLook()` once (GufyApp); sheets and full-screen covers inherit it.

private struct StillLookKey: EnvironmentKey {
    static let defaultValue = false
}

private struct SaverLookKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stillLook: Bool {
        get { self[StillLookKey.self] }
        set { self[StillLookKey.self] = newValue }
    }

    // True only when the Saver look is on (not for Low Power Mode alone). With it, every screen's ground is
    // pure #000 (Color.black): no cover-coloured tints or gradients behind the content, and no coloured glow
    // shadows. `stillLook` is always true too when this is true.
    var saverLook: Bool {
        get { self[SaverLookKey.self] }
        set { self[SaverLookKey.self] = newValue }
    }
}

// Works out the flag from LookStore.saver and LowPowerWatcher (both change by events; nothing polls).
private struct ProvidesStillLook: ViewModifier {
    @ObservedObject private var lowPower = LowPowerWatcher.shared

    func body(content: Content) -> some View {
        let saver = LookStore.shared.saver
        return content
            .environment(\.stillLook, StillRule.isStill(saver: saver, lowPower: lowPower.isOn))
            .environment(\.saverLook, saver)
    }
}

extension View {
    func providesStillLook() -> some View { modifier(ProvidesStillLook()) }

    // Counts this effect for the -FxProbe UI test while it is on screen and `active` (no cost without -FxProbe).
    func fxMarker(_ kind: FxProbe.Kind, active: Bool = true) -> some View {
        modifier(FxMarker(kind: kind, active: active))
    }
}

// UI-test probe: launched with -FxProbe, every view marked with `.fxMarker` adds itself to a count while it is
// on screen, and FxProbeLabel shows the counts as the accessibility label of element "fxProbe":
// "blur=<n> motion=<m>". Without -FxProbe nothing is counted and the label is not drawn.
@MainActor
final class FxProbe: ObservableObject {
    enum Kind { case blur, motion }

    static let enabled = ProcessInfo.processInfo.arguments.contains("-FxProbe")
    static let shared = FxProbe()

    @Published private(set) var blur = 0
    @Published private(set) var motion = 0

    func add(_ kind: Kind, _ delta: Int) {
        switch kind {
        case .blur: blur = max(0, blur + delta)
        case .motion: motion = max(0, motion + delta)
        }
    }

    var label: String { "blur=\(blur) motion=\(motion)" }
}

private struct FxMarker: ViewModifier {
    let kind: FxProbe.Kind
    let active: Bool
    @State private var counted = false

    func body(content: Content) -> some View {
        if FxProbe.enabled {
            content
                .onAppear { set(active) }
                .onDisappear { set(false) }
                .onChange(of: active) { _, now in set(now) }
        } else {
            content
        }
    }

    private func set(_ on: Bool) {
        guard on != counted else { return }
        counted = on
        FxProbe.shared.add(kind, on ? 1 : -1)
    }
}

// Put once at the top of the window (GufyApp), above everything. Invisible; only for UI tests.
struct FxProbeLabel: View {
    @ObservedObject private var probe = FxProbe.shared

    var body: some View {
        if FxProbe.enabled {
            Text(probe.label)
                .font(.system(size: 2))
                .opacity(0.02)
                .allowsHitTesting(false)
                .accessibilityLabel(probe.label)
                .accessibilityIdentifier("fxProbe")
        }
    }
}
