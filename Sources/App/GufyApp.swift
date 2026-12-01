import SwiftUI

@main
struct GufyApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var tone = TonePlayer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(tone)
        }
    }
}
