import SwiftUI
import UIKit

@main
struct GufyApp: App {
    @StateObject private var model: AppModel
    @StateObject private var player: PlayerModel
    @StateObject private var tone = TonePlayer()
    @Environment(\.scenePhase) private var scenePhase

    // The player needs the app model, so both are made together.
    init() {
        let build = Bundle.main.object(forInfoDictionaryKey: "GufyCommit") as? String ?? ""
        RunMarker.appLaunched(build: build)
        Self.setUpNavigationBarFonts()
        let app = AppModel()
        _model = StateObject(wrappedValue: app)
        _player = StateObject(wrappedValue: PlayerModel(app: app))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .font(Velvet.Font.body)
                .preferredColorScheme(.dark)
                .environmentObject(model)
                .environmentObject(player)
                .environmentObject(tone)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        RunMarker.appWentToBackground(playing: player.isPlaying)
                    } else if phase == .active {
                        RunMarker.appBecameActive()
                    }
                }
        }
    }

    // Navigation titles use the Velvet fonts too (they scale with Dynamic Type).
    private static func setUpNavigationBarFonts() {
        let small = UIFont(name: "Manrope-Bold", size: 17)
        let large = UIFont(name: "Newsreader16pt-Medium", size: 34)
        let bar = UINavigationBar.appearance()
        if let small = small {
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small)]
        }
        if let large = large {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        }
    }
}
