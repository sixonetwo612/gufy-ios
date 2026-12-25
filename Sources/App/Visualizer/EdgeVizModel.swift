import SwiftUI

// The mini player edge visualizer's saved settings (Settings › Mini player edge).
// Off by default. Saved as one small JSON value, like the equalizer's.
@MainActor
final class EdgeVizModel: ObservableObject {
    @Published var settings: EdgeVizSettings {
        didSet {
            let clean = settings.cleaned
            if clean != settings { settings = clean }
            save()
            if (oldValue.style != .off) != (settings.style != .off) { onWantedChanged?(settings.style != .off) }
        }
    }

    // EqualizerModel hears about it, because the audio tap must exist while the line is on.
    var onWantedChanged: ((Bool) -> Void)?

    private static let saveKey = "edgeviz.settings.v1"
    private let defaults: UserDefaults
    private let persists: Bool

    // The demo (-FakePlex) starts clean and saves nothing, so UI tests leave nothing behind.
    init(defaults: UserDefaults = .standard,
         isFake: Bool = ProcessInfo.processInfo.arguments.contains("-FakePlex")) {
        self.defaults = defaults
        persists = !isFake
        if isFake, let look = Self.launchLook() {
            // UI tests only: `-EdgeVizLook milkLine` starts the demo with that look already on.
            settings = EdgeVizSettings(style: look)
        } else if !isFake, let data = defaults.data(forKey: Self.saveKey),
           let saved = try? JSONDecoder().decode(EdgeVizSettings.self, from: data) {
            settings = saved.cleaned
        } else {
            settings = EdgeVizSettings()
        }
    }

    // After a settings restore: read the saved line settings again (the demo saves nothing, so it keeps its own).
    func reloadFromDefaults() {
        guard persists else { return }
        if let data = defaults.data(forKey: Self.saveKey), let saved = try? JSONDecoder().decode(EdgeVizSettings.self, from: data) {
            settings = saved.cleaned
        } else {
            settings = EdgeVizSettings()
        }
    }

    private static func launchLook() -> EdgeVizStyle? {
        let args = ProcessInfo.processInfo.arguments
        guard let at = args.firstIndex(of: "-EdgeVizLook"), at + 1 < args.count else { return nil }
        return EdgeVizStyle(rawValue: args[at + 1])
    }

    private func save() {
        guard persists, let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.saveKey)
    }
}

// Low Power Mode right now. The simulator has no such switch, so UI tests launch with -FakeLowPower.
enum LowPowerNow {
    private static let faked = ProcessInfo.processInfo.arguments.contains("-FakeLowPower")
    static var isOn: Bool { faked || ProcessInfo.processInfo.isLowPowerModeEnabled }
}

// Whether Low Power Mode is on. Changes arrive as an event; nothing polls.
@MainActor
final class LowPowerWatcher: ObservableObject {
    static let shared = LowPowerWatcher()
    @Published private(set) var isOn = LowPowerNow.isOn
    private var token: NSObjectProtocol?

    private init() {
        token = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isOn = LowPowerNow.isOn }
        }
    }
}
