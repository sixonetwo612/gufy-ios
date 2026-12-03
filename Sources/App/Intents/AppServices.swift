import Foundation

// The app's models, reachable from App Intents (Siri, Shortcuts, Spotlight), which run
// outside SwiftUI but inside the app's own process. Set once in GufyApp.init, before
// any intent can run, and never cleared.
@MainActor
enum AppServices {
    static var app: AppModel?
    static var player: PlayerModel?
    static var mixes: MixesModel?
    static var listening: ListeningModel?
    static var wake: WakeAlarmModel?
    static var account: GufyAccountModel?
    static var equalizer: EqualizerModel?
    static var karaoke: KaraokeModel?
    static var stem: StemMixerModel?
    static let router = AppRouter()
}
