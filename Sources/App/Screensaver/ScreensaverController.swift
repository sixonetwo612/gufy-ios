import SwiftUI
import UIKit
import Combine

// The app-wide screensaver. It knows: playing (from the player, read only), charging (battery
// notification, no polling) and when anything last touched the screen. While the rules say the
// screen must stay awake it turns the idle timer off and sets ONE timer for the moment the
// screensaver is due. No timer exists while the screen need not stay awake.
@MainActor
final class ScreensaverController {
    static let shared = ScreensaverController()

    private var player: PlayerModel?
    private var app: AppModel?
    private var equalizer: EqualizerModel?
    private var songInfo: SongInfoModel?
    private var started = false

    private var playing = false
    private var charging = false
    private var lastTouch = ProcessInfo.processInfo.systemUptime
    private var work: DispatchWorkItem?
    private var armedAfter: Double = 0
    private var window: UIWindow?
    private var watched = NSHashTable<UIWindow>.weakObjects()
    private var tokens: [NSObjectProtocol] = []
    private var playingWatch: AnyCancellable?

    private let demoAfter = ScreensaverTiming.demoAfterSeconds(arguments: ProcessInfo.processInfo.arguments)
    private let pretendCharging = ScreensaverTiming.demoPretendsCharging(arguments: ProcessInfo.processInfo.arguments)

    // Called once from GufyApp.
    func start(player: PlayerModel, app: AppModel, equalizer: EqualizerModel, songInfo: SongInfoModel) {
        guard !started else { return }
        started = true
        self.player = player
        self.app = app
        self.equalizer = equalizer
        self.songInfo = songInfo
        playing = player.isPlaying

        UIDevice.current.isBatteryMonitoringEnabled = true
        readBattery()

        playingWatch = player.$isPlaying.removeDuplicates().sink { [weak self] value in
            MainActor.assumeIsolated {
                self?.playing = value
                self?.evaluate()
            }
        }
        listen(UIDevice.batteryStateDidChangeNotification) { me in
            me.readBattery()
            me.evaluate()
        }
        listen(UserDefaults.didChangeNotification) { $0.evaluate() }
        listen(UIApplication.didEnterBackgroundNotification) { $0.evaluate() }
        listen(UIApplication.didBecomeActiveNotification) { me in
            me.lastTouch = ProcessInfo.processInfo.systemUptime
            me.watchWindows()
            me.evaluate()
        }
        listen(UIWindow.didBecomeKeyNotification) { $0.watchWindows() }
        watchWindows()
        evaluate()
    }

    private func listen(_ name: Notification.Name, _ action: @escaping (ScreensaverController) -> Void) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let me = self { action(me) } }
        }
        tokens.append(token)
    }

    // MARK: what we know

    private func readBattery() {
        let state = UIDevice.current.batteryState
        charging = pretendCharging || state == .charging || state == .full
    }

    private func flag(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }

    private var isOn: Bool { flag(Screensaver.onKey, true) }
    private var onlyCharging: Bool { flag(Screensaver.onlyChargingKey, true) }
    private var minutes: Int { UserDefaults.standard.object(forKey: Screensaver.afterKey) as? Int ?? Screensaver.defaultAfter }
    private var idleSeconds: Double { ProcessInfo.processInfo.systemUptime - lastTouch }

    private var keepAwake: Bool {
        UIApplication.shared.applicationState != .background
            && Screensaver.keepAwake(on: isOn, onlyCharging: onlyCharging, charging: charging, playing: playing)
    }

    // MARK: touches

    // Every window of the app gets a touch watcher that never cancels or delays touches.
    private func watchWindows() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene, windowScene.session.role == .windowApplication else { continue }
            for candidate in windowScene.windows where candidate !== window && !watched.contains(candidate) {
                watched.add(candidate)
                candidate.addGestureRecognizer(TouchSpy { [weak self] fresh in self?.touched(newFinger: fresh) })
            }
        }
    }

    // A new finger re-arms the timer; moving fingers only note the time (the timer re-checks when it fires).
    private func touched(newFinger: Bool) {
        lastTouch = ProcessInfo.processInfo.systemUptime
        guard newFinger, window == nil else { return }
        work?.cancel()
        work = nil
        evaluate()
    }

    // MARK: the rules

    private func evaluate() {
        let keep = keepAwake
        if UIApplication.shared.isIdleTimerDisabled != keep { UIApplication.shared.isIdleTimerDisabled = keep }
        if !keep {
            work?.cancel()
            work = nil
            hide()
            return
        }
        if window == nil { arm() }
    }

    // One one-shot timer for the moment the screensaver is due.
    private func arm() {
        let after = ScreensaverTiming.afterSeconds(minutes: minutes, demoOverride: demoAfter)
        if work != nil && armedAfter == after { return }
        work?.cancel()
        armedAfter = after
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.fired() }
        }
        work = item
        let wait = ScreensaverTiming.secondsUntilDue(afterSeconds: after, idleSeconds: idleSeconds)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: item)
    }

    private func fired() {
        work = nil
        let due = ScreensaverTiming.shouldShow(on: isOn, onlyCharging: onlyCharging, charging: charging, playing: playing,
                                               idleSeconds: idleSeconds, afterMinutes: minutes, demoOverride: demoAfter)
        if due && UIApplication.shared.applicationState == .active { show() } else { evaluate() }
    }

    // MARK: the screensaver window

    private func show() {
        guard window == nil, let player, let app, let equalizer, let songInfo,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.session.role == .windowApplication && $0.activationState == .foregroundActive })
        else { return }
        let root = ScreensaverView()
            .environmentObject(player)
            .environmentObject(app)
            .environmentObject(equalizer)
            .environmentObject(songInfo)
            .preferredColorScheme(.dark)
        let controller = UIHostingController(rootView: root)
        controller.view.backgroundColor = .black
        let made = UIWindow(windowScene: scene)
        made.windowLevel = .alert + 1
        made.backgroundColor = .black
        made.rootViewController = controller
        made.isHidden = false
        window = made
    }

    private func hide() {
        guard let old = window else { return }
        window = nil
        old.rootViewController = nil     // lets the visualizer stop
        old.isHidden = true
    }

    // A tap on the screensaver: it goes away, and the tap counts as a touch.
    func tapped() {
        lastTouch = ProcessInfo.processInfo.systemUptime
        hide()
        evaluate()
    }
}

// Watches touches without ever getting in their way.
private final class TouchSpy: UIGestureRecognizer {
    private let onTouch: @MainActor (Bool) -> Void

    init(_ onTouch: @escaping @MainActor (Bool) -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { onTouch(true) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { onTouch(false) }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}
