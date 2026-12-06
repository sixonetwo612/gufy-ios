import SwiftUI
import UIKit

// Home screen quick actions: hold the app icon and pick one. The four items are listed in
// project.yml (UIApplicationShortcutItems); this file receives the tap and does the work.
// The app may still be starting when the tap arrives, so the request waits (with no timer)
// until the library is ready; the tab view asks again each time something it needs loads.
// A request older than 20 seconds is dropped, so a late-loading mix never starts music by surprise.
@MainActor
final class QuickActions: ObservableObject {
    static let shared = QuickActions()

    enum Action: String {
        case continuePlaying = "xyz.gufy.player.continue"
        case shuffle = "xyz.gufy.player.shuffle"
        case search = "xyz.gufy.player.search"
        case topMix = "xyz.gufy.player.topmix"
    }

    // How long a tap stays valid while the library loads.
    nonisolated static let patience: TimeInterval = 20

    @Published private(set) var pending: Action?
    private var askedAt = Date.distantPast

    // The system delivered a quick action.
    func receive(_ type: String) {
        guard let action = Action(rawValue: type) else { return }
        pending = action
        askedAt = Date()
        Log.shared.write("quick action: \(action.rawValue.split(separator: ".").last ?? "")")
        runPending()
    }

    // Does the waiting action if everything it needs is loaded. Safe to call at any time.
    func runPending() {
        guard let action = pending else { return }
        if Date().timeIntervalSince(askedAt) > Self.patience { pending = nil; return }
        guard let app = AppServices.app, let player = AppServices.player, app.phase == .ready else { return }
        switch action {
        case .search:
            pending = nil
            AppServices.router.openSearch = true
        case .continuePlaying:
            if player.currentTrack != nil {
                pending = nil
                player.play()
            } else {
                // Nothing to carry on with: shuffle the library instead.
                shuffleLibrary(app: app, player: player)
            }
        case .shuffle:
            shuffleLibrary(app: app, player: player)
        case .topMix:
            guard let mixes = AppServices.mixes else { return }
            // "On repeat" first, else the first mix that has songs. Wait while the mixes load.
            let ordered = mixes.mixes.sorted { ($0.id == "onrepeat" ? 0 : 1) < ($1.id == "onrepeat" ? 0 : 1) }
            guard let found = ordered.first(where: { !mixes.tracks(of: $0).isEmpty }) else { return }
            pending = nil
            player.play(tracks: mixes.tracks(of: found), from: 0, shuffle: false)
        }
    }

    private func shuffleLibrary(app: AppModel, player: PlayerModel) {
        let tracks = app.index.tracks
        guard !tracks.isEmpty else { return }   // the library is still loading
        pending = nil
        player.playShuffled(tracks: tracks)
    }
}

// Hands the system's quick action to QuickActions, on a cold start and when the app is already open.
final class GufyAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            let type = item.type
            Task { @MainActor in QuickActions.shared.receive(type) }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        // An external screen (AirPlay mirroring or a cable) gets the TV visualizer's scene delegate.
        if connectingSceneSession.role == .windowExternalDisplayNonInteractive {
            config.delegateClass = TVSceneDelegate.self
            return config
        }
        config.delegateClass = GufySceneDelegate.self
        return config
    }

    // Portrait everywhere; sideways only while Now Playing allows it (OrientationLock).
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

final class GufySceneDelegate: NSObject, UIWindowSceneDelegate {
    // The app was already running (in the background or open).
    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        let type = shortcutItem.type
        Task { @MainActor in QuickActions.shared.receive(type) }
        completionHandler(true)
    }
}
