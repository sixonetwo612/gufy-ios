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
        if !isFake, let data = defaults.data(forKey: Self.saveKey),
           let saved = try? JSONDecoder().decode(EdgeVizSettings.self, from: data) {
            settings = saved.cleaned
        } else {
            settings = EdgeVizSettings()
        }
    }

    private func save() {
        guard persists, let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.saveKey)
    }
}

// Whether Low Power Mode is on. Changes arrive as an event; nothing polls.
@MainActor
final class LowPowerWatcher: ObservableObject {
    static let shared = LowPowerWatcher()
    @Published private(set) var isOn = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var token: NSObjectProtocol?

    private init() {
        token = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isOn = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
    }
}
