import SwiftUI
import UIKit

@main
struct GufyApp: App {
    @StateObject private var model: AppModel
    @StateObject private var player: PlayerModel
    @StateObject private var listening: ListeningModel
    @StateObject private var mixes: MixesModel
    @StateObject private var tone = TonePlayer()
    @StateObject private var wake: WakeAlarmModel
    @StateObject private var account: GufyAccountModel
    @StateObject private var equalizer: EqualizerModel
    @StateObject private var automix: AutoMixModel
    @Environment(\.scenePhase) private var scenePhase

    // The player needs the app model, so both are made together.
    init() {
        let build = Bundle.main.object(forInfoDictionaryKey: "GufyCommit") as? String ?? ""
        RunMarker.appLaunched(build: build)
        Self.setUpNavigationBarFonts()
        let app = AppModel()
        _model = StateObject(wrappedValue: app)
        let heard = ListeningModel(app: app)
        _listening = StateObject(wrappedValue: heard)
        let playing = PlayerModel(app: app, listening: heard)
        _player = StateObject(wrappedValue: playing)
        let made = MixesModel(app: app, listening: heard)
        made.isPlayerBusy = { [weak playing] in playing?.isStartingSong ?? false }
        _mixes = StateObject(wrappedValue: made)
        let alarms = WakeAlarmModel(app: app, player: playing, mixes: made)
        _wake = StateObject(wrappedValue: alarms)
        // App Intents (Siri, Shortcuts, Spotlight) reach the models through here.
        AppServices.app = app
        AppServices.player = playing
        AppServices.mixes = made
        AppServices.wake = alarms
        let signedIn = GufyAccountModel()
        _account = StateObject(wrappedValue: signedIn)
        let eq = EqualizerModel()
        _equalizer = StateObject(wrappedValue: eq)
        AppServices.account = signedIn
        AppServices.equalizer = eq
        // AutoMix: blends made by the Gufy server (the demo uses a fake maker with -FakeAutoMix).
        let demo = ProcessInfo.processInfo.arguments.contains("-FakePlex")
        let maker: BlendMaker
        if demo {
            maker = FakeBlendMaker()
        } else {
            maker = ServerBlendMaker(client: signedIn.client)
        }
        let mixer = AutoMixModel(maker: maker, isFake: demo)
        mixer.isSignedIn = { [weak signedIn] in signedIn?.username != nil }
        signedIn.onSignedIn = { [weak mixer] in mixer?.accountSignedIn() }
        _automix = StateObject(wrappedValue: mixer)
        playing.automix = mixer
        WidgetBridgeSetup.install()
        Log.shared.write(SharedContainer.launchLogLine())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .font(Velvet.Font.body)
                .preferredColorScheme(.dark)
                .environmentObject(model)
                .environmentObject(player)
                .environmentObject(listening)
                .environmentObject(mixes)
                .environmentObject(tone)
                .environmentObject(wake)
                .environmentObject(account)
                .environmentObject(equalizer)
                .environmentObject(automix)
                .environmentObject(AppServices.router)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        RunMarker.appWentToBackground(playing: player.isPlaying)
                        listening.appBackgrounded()
                        account.flush()
                    } else if phase == .active {
                        RunMarker.appBecameActive()
                        listening.flushSync()
                        WidgetSync.shared.appBecameActive()
                        mixes.refreshIfDue()
                        wake.syncWithSystem()
                        account.flush()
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
