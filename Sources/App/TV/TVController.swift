import SwiftUI
import UIKit

// "Visualizer on TV" (Settings -> Screensaver). Key and default.
enum TVSettings {
    static let key = "tv.visualizer"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

// Shows the full-screen visualizer on an external screen (AirPlay mirroring or a cable) while the
// phone keeps its normal screen. The system hands the app a scene for that screen (see
// GufyAppDelegate); this controller puts a window with Milk in it. Nothing runs when the screen
// is gone, the setting is off, the app is in the background or music is paused.
@MainActor
final class TVController {
    static let shared = TVController()

    private var player: PlayerModel?
    private var app: AppModel?
    private var equalizer: EqualizerModel?
    private var songInfo: SongInfoModel?
    private var scene: UIWindowScene?
    private var window: UIWindow?
    private var tokens: [NSObjectProtocol] = []
    private var started = false

    // Called once from GufyApp.
    func start(player: PlayerModel, app: AppModel, equalizer: EqualizerModel, songInfo: SongInfoModel) {
        guard !started else { return }
        started = true
        self.player = player
        self.app = app
        self.equalizer = equalizer
        self.songInfo = songInfo
        for name in [UserDefaults.didChangeNotification, UIApplication.didEnterBackgroundNotification,
                     UIApplication.didBecomeActiveNotification] {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            tokens.append(token)
        }
        refresh()
    }

    // The scene delegate tells us about the external screen.
    func sceneConnected(_ connected: UIWindowScene) {
        scene = connected
        refresh()
    }

    func sceneDisconnected(_ gone: UIWindowScene) {
        guard scene === gone else { return }
        tearDown()
        scene = nil
    }

    private func refresh() {
        guard let scene else { return }
        guard TVSettings.isOn else {
            // Off: take the window away and hand the screen back, so it just mirrors the phone again.
            tearDown()
            self.scene = nil
            UIApplication.shared.requestSceneSessionDestruction(scene.session, options: nil, errorHandler: nil)
            return
        }
        if UIApplication.shared.applicationState == .background {
            tearDown()
        } else if window == nil {
            build(on: scene)
        }
    }

    private func build(on scene: UIWindowScene) {
        guard let player, let app, let equalizer, let songInfo else { return }
        let root = TVView()
            .environmentObject(player)
            .environmentObject(app)
            .environmentObject(equalizer)
            .environmentObject(songInfo)
            .preferredColorScheme(.dark)
        let controller = UIHostingController(rootView: root)
        controller.view.backgroundColor = .black
        let made = UIWindow(windowScene: scene)
        made.rootViewController = controller
        made.backgroundColor = .black
        made.isHidden = false
        window = made
    }

    private func tearDown() {
        guard let old = window else { return }
        window = nil
        old.rootViewController = nil     // lets the visualizer stop drawing
        old.isHidden = true
    }
}

// The scene delegate for the external screen (role windowExternalDisplayNonInteractive).
final class TVSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        Task { @MainActor in TVController.shared.sceneConnected(windowScene) }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        guard let windowScene = scene as? UIWindowScene else { return }
        Task { @MainActor in TVController.shared.sceneDisconnected(windowScene) }
    }
}
