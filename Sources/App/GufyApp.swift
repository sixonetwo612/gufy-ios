import SwiftUI

@main
struct GufyApp: App {
    @StateObject private var model: AppModel
    @StateObject private var player: PlayerModel
    @StateObject private var tone = TonePlayer()

    // The player needs the app model, so both are made together.
    init() {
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
        }
    }
}
