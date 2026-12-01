import SwiftUI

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
        let app = AppModel()
        _model = StateObject(wrappedValue: app)
        _player = StateObject(wrappedValue: PlayerModel(app: app))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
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
}
