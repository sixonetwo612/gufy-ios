import SwiftUI
import UIKit

@main
struct GufyApp: App {
    // Receives the home screen quick actions (hold the app icon).
    @UIApplicationDelegateAdaptor(GufyAppDelegate.self) private var appDelegate
    @StateObject private var model: AppModel
    @StateObject private var player: PlayerModel
    @StateObject private var listening: ListeningModel
    @StateObject private var mixes: MixesModel
    @StateObject private var tone: TonePlayer
    @StateObject private var wake: WakeAlarmModel
    @StateObject private var account: GufyAccountModel
    @StateObject private var equalizer: EqualizerModel
    @StateObject private var edgeViz: EdgeVizModel
    @StateObject private var automix: AutoMixModel
    @StateObject private var songInfo: SongInfoModel
    @StateObject private var karaoke: KaraokeModel
    @StateObject private var stemMixer: StemMixerModel
    @StateObject private var headGestures: HeadGestureController   // nod to like, shake to skip
    @StateObject private var downloads: DownloadsModel
    @StateObject private var settingsBackup: SettingsBackupModel
    @StateObject private var party: PartyModel
    @StateObject private var friends: FriendsModel          // Batch 9c
    @StateObject private var listenAlong: ListenAlongModel  // Batch 9c
    @StateObject private var blends: BlendsModel            // Batch 9c
    @Environment(\.scenePhase) private var scenePhase

    // The player needs the app model, so both are made together.
    init() {
        SpeedProbe.startIfAsked()   // only with -SpeedRun (speed measurements)
        // UI tests: -ResetLook puts the saved look back to Classic (a test that picked one must not leak it).
        if ProcessInfo.processInfo.arguments.contains("-ResetLook") {
            for key in [LookKeys.skin, LookKeys.skinFollowsEra, LookKeys.skinByEra,
                        LookKeys.skinShuffle, LookKeys.saver] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        // UI tests: -ResetHeadGestures puts "Nod to like, shake to skip" back to its default (off).
        if ProcessInfo.processInfo.arguments.contains("-ResetHeadGestures") {
            UserDefaults.standard.removeObject(forKey: HeadGestureRules.settingKey)
        }
        let build = Bundle.main.object(forInfoDictionaryKey: "GufyCommit") as? String ?? ""
        RunMarker.appLaunched(build: build)
        DiagnosticsWatcher.shared.start()
        StderrToFile.startForUITests()       // Debug + -FakePlex only: stderr goes to Documents/stderr.log
        // Debug builds only: logs main-thread stalls to gufy.log. Off in a speed run, which it would slow.
        if !SpeedProbe.isOn { MainThreadWatchdog.shared.start() }
        Self.setUpNavigationBarFonts()
        let app = AppModel()
        SpeedProbe.shared?.mark("appModel")
        SpeedProbe.shared?.model = app
        _model = StateObject(wrappedValue: app)
        let tonePlayer = TonePlayer()
        _tone = StateObject(wrappedValue: tonePlayer)
        let heard = ListeningModel(app: app)
        _listening = StateObject(wrappedValue: heard)
        let playing = PlayerModel(app: app, listening: heard)
        _player = StateObject(wrappedValue: playing)
        // Downloads (Phase 10): the player plays downloaded files first and obeys Offline mode.
        let saving = DownloadsModel(app: app)
        playing.downloads = saving
        _downloads = StateObject(wrappedValue: saving)
        let made = MixesModel(app: app, listening: heard)
        made.isPlayerBusy = { [weak playing] in playing?.isStartingSong ?? false }
        _mixes = StateObject(wrappedValue: made)
        let alarms = WakeAlarmModel(app: app, player: playing, mixes: made)
        _wake = StateObject(wrappedValue: alarms)
        // App Intents (Siri, Shortcuts, Spotlight) reach the models through here.
        AppServices.app = app
        AppServices.player = playing
        AppServices.mixes = made
        AppServices.listening = heard
        AppServices.wake = alarms
        let signedIn = GufyAccountModel()
        _account = StateObject(wrappedValue: signedIn)
        let eq = EqualizerModel()
        _equalizer = StateObject(wrappedValue: eq)
        AppServices.account = signedIn
        AppServices.equalizer = eq
        // The mini player edge line: while it is on, songs get the audio tap that measures the sound.
        let edge = EdgeVizModel()
        edge.onWantedChanged = { [weak eq] on in eq?.setEdgeVizWanted(on) }
        eq.setEdgeVizWanted(edge.settings.style != .off)
        _edgeViz = StateObject(wrappedValue: edge)
        // AutoMix: blends made by the Gufy server (the demo uses a fake maker with -FakeAutoMix).
        let demo = ProcessInfo.processInfo.arguments.contains("-FakePlex")
        // Fake mode and UI tests never touch the real earlier-queues file.
        if demo { QueueHistory.shared = QueueHistory(file: nil) }
        // One book of song hashes for everything that names songs to the server.
        let hashes = HashBook()
        let maker: BlendMaker
        if demo {
            maker = FakeBlendMaker()
        } else {
            maker = ServerBlendMaker(client: signedIn.client, hashes: hashes)
        }
        let mixer = AutoMixModel(maker: maker, isFake: demo)
        mixer.isSignedIn = { [weak signedIn] in signedIn?.username != nil }
        _automix = StateObject(wrappedValue: mixer)
        playing.automix = mixer
        // Song info and Karaoke (Phase 7): what the server worked out about a song, and its voice.
        let info = SongInfoModel(client: signedIn.client, hashes: hashes, isFake: demo)
        info.isSignedIn = { [weak signedIn] in signedIn?.username != nil }
        _songInfo = StateObject(wrappedValue: info)
        let singer = KaraokeModel(client: signedIn.client, hashes: hashes, app: app, isFake: demo)
        singer.isSignedIn = { [weak signedIn] in signedIn?.username != nil }
        singer.player = playing
        _karaoke = StateObject(wrappedValue: singer)
        AppServices.karaoke = singer
        // The 4-part stem mixer (Phase 7B): the same song hash and server as Karaoke, its own masks.
        let stems = StemMixerModel(client: signedIn.client, hashes: hashes, app: app, isFake: demo)
        stems.isSignedIn = { [weak signedIn] in signedIn?.username != nil }
        stems.player = playing
        // Downloaded songs also keep their stem mixer masks (needs the same server, sign-in and song hashes).
        saving.gufyClient = signedIn.client
        saving.gufyHashes = hashes
        saving.isGufySignedIn = { [weak signedIn] in signedIn?.username != nil }
        _stemMixer = StateObject(wrappedValue: stems)
        AppServices.stem = stems
        // Nod to like, shake to skip: listens only with its Settings switch on and music playing.
        _headGestures = StateObject(wrappedValue: HeadGestureController(player: playing, listening: heard))
        // Crossfeed for headphones (Batch 9b): follows its settings and the audio output, at events only.
        CrossfeedAudio.start()
        // -FakeArt: a made-up art manifest with tiny pictures (no server).
        ArtFakeFixtures.installIfRequested()
        // The user's own moving covers: the store gets the server client (not in the demo).
        if !demo {
            OwnMotionCoverStore.shared.configure(client: signedIn.client, isSignedIn: { [weak signedIn] in signedIn?.username != nil })
            ArtStore.shared.configure(client: signedIn.client, isSignedIn: { [weak signedIn] in signedIn?.username != nil },
                                      network: { [weak app] in app?.network.state ?? NetworkState() })
        }
        // Song traits (Batch 5): the sound of every library song, asked of the Gufy server on Wi-Fi.
        if !demo {
            let traits = TraitsStore.shared
            traits.configure(client: signedIn.client, isSignedIn: { [weak signedIn] in signedIn?.username != nil },
                             network: { [weak app] in app?.network.state ?? NetworkState() })
            Task { await traits.loadFromDisk() }
        }
        signedIn.onSignedIn = { [weak mixer, weak singer, weak stems, weak info, weak app] in
            mixer?.accountSignedIn()
            singer?.accountSignedIn()
            stems?.accountSignedIn()
            info?.accountSignedIn()
            OwnMotionCoverStore.shared.refreshIfDue()
            ArtStore.shared.refreshIfDue()
            TraitsStore.shared.accountSignedIn(tracks: app?.index.tracks ?? [])
        }
        // Settings backup to the Gufy server (when signed in); tried when the app goes to the background.
        let backup = SettingsBackupModel(
            client: signedIn.client, isSignedIn: { [weak signedIn] in signedIn?.username != nil }, isFake: demo)
        // After a restore, every live settings model reads its storage again, so the change shows at once.
        backup.onRestored = { [weak eq, weak edge, weak mixer, weak stems] in
            eq?.reloadFromDefaults()
            edge?.reloadFromDefaults()
            mixer?.reloadFromDefaults()
            LookStore.shared.reloadFromDefaults()
            stems?.reloadFromDefaults()
            PinnedModel.shared.reloadFromDefaults()
            SuggestLessStore.shared.reloadFromDefaults()
            SmartPlaylistStore.shared.reloadFromDefaults()
        }
        _settingsBackup = StateObject(wrappedValue: backup)
        // The party queue (Batch 5b): the real Gufy server, or a made-up party in memory with -FakeParty.
        let fakeParty = ProcessInfo.processInfo.arguments.contains("-FakeParty")
        let partyService: PartyService = fakeParty ? FakePartyServer(library: app.index.tracks) : signedIn.client
        let partyModel = PartyModel(
            service: partyService, player: playing, isFake: fakeParty,
            tracks: { [weak app] in app?.index.tracks ?? [] },
            isSignedIn: { [weak signedIn] in fakeParty || signedIn?.username != nil },
            pageBase: { [weak signedIn] in
                if fakeParty { return URL(string: "https://gufy.example.com") }
                // The Away address (https) when set, else the Home address.
                let text = GufyAddress.normalizeAway(signedIn?.awayText ?? "") ?? GufyAddress.normalizeHome(signedIn?.homeText ?? "")
                return text.flatMap { URL(string: $0) }
            },
            upload: { tracks in
                if fakeParty { return true }
                return await LibraryUploader.shared.uploadIfNeeded(tracks: tracks, client: signedIn.client, scope: signedIn.uploadScope, force: true)
            })
        _party = StateObject(wrappedValue: partyModel)
        // Batch 9c: friends, listen along and blends: the real Gufy server, or made-up ones in memory with -FakeFriends.
        let fakeFriends = ProcessInfo.processInfo.arguments.contains("-FakeFriends")
        let friendsSignedIn: () -> Bool = { [weak signedIn] in fakeFriends || signedIn?.username != nil }
        _friends = StateObject(wrappedValue: FriendsModel(
            service: fakeFriends ? FakeFriendsServer() as FriendsService : signedIn.client, player: playing, isFake: fakeFriends,
            isSignedIn: friendsSignedIn))
        _listenAlong = StateObject(wrappedValue: ListenAlongModel(
            service: fakeFriends ? FakeListenAlongServer(library: app.index.tracks) as ListenAlongService : signedIn.client,
            player: playing, party: partyModel, isFake: fakeFriends,
            tracks: { [weak app] in app?.index.tracks ?? [] }, isSignedIn: friendsSignedIn,
            myName: { [weak signedIn] in fakeFriends ? "me" : signedIn?.username }))
        _blends = StateObject(wrappedValue: BlendsModel(
            service: fakeFriends ? FakeBlendServer(library: app.index.tracks) as BlendService : signedIn.client,
            player: playing, isFake: fakeFriends,
            tracks: { [weak app] in app?.index.tracks ?? [] }, isSignedIn: friendsSignedIn))
        WidgetBridgeSetup.install()
        // Screensaver and the TV visualizer: app-wide, they only watch the player.
        ScreensaverController.shared.start(player: playing, app: app, equalizer: eq, songInfo: info)
        TVController.shared.start(player: playing, app: app, equalizer: eq, songInfo: info)
        // Debug only: stall lines count which shared model kept changing (TODO.md, CI notes).
        let watchdog = MainThreadWatchdog.shared
        watchdog.watch(app, as: "AppModel")
        watchdog.watch(tonePlayer, as: "TonePlayer")
        watchdog.watch(playing, as: "PlayerModel")
        watchdog.watch(heard, as: "ListeningModel")
        watchdog.watch(saving, as: "DownloadsModel")
        watchdog.watch(made, as: "MixesModel")
        watchdog.watch(alarms, as: "WakeAlarmModel")
        watchdog.watch(signedIn, as: "GufyAccountModel")
        watchdog.watch(eq, as: "EqualizerModel")
        watchdog.watch(edge, as: "EdgeVizModel")
        watchdog.watch(mixer, as: "AutoMixModel")
        watchdog.watch(info, as: "SongInfoModel")
        watchdog.watch(singer, as: "KaraokeModel")
        watchdog.watch(stems, as: "StemMixerModel")
        watchdog.watch(backup, as: "SettingsBackupModel")
        watchdog.watch(partyModel, as: "PartyModel")
        watchdog.watch(EdgeBarFrame.shared, as: "EdgeBarFrame")
        watchdog.watch(LowPowerWatcher.shared, as: "LowPowerWatcher")
        Log.shared.write(SharedContainer.launchLogLine())
        SpeedProbe.shared?.mark("initEnd")
    }

    var body: some Scene {
        // Taken out here so the background task closure does not capture the whole app struct.
        let saving: DownloadsModel = downloads
        return WindowGroup {
            RootView()
                .modifier(ReleaseRadarRounds())
                .providesStillLook()
                .overlay(alignment: .topLeading) { FxProbeLabel() }
                .overlay(alignment: .bottomTrailing) { SpeedResultLabel() }
                .preferredColorScheme(.dark)
                .environmentObject(model)
                .environmentObject(player)
                .environmentObject(listening)
                .environmentObject(mixes)
                .environmentObject(tone)
                .environmentObject(wake)
                .environmentObject(account)
                .environmentObject(equalizer)
                .environmentObject(edgeViz)
                .environmentObject(automix)
                .environmentObject(songInfo)
                .environmentObject(karaoke)
                .environmentObject(stemMixer)
                .environmentObject(downloads)
                .environmentObject(settingsBackup)
                .environmentObject(party)
                .environmentObject(friends)
                .environmentObject(listenAlong)
                .environmentObject(blends)
                .environmentObject(AppServices.router)
                // A shared gufy:// link was tapped.
                .onOpenURL { url in
                    if let code = ListenLink.code(from: url) {
                        AppServices.router.listenCode = code
                    } else if let code = PartyLink.code(from: url) {
                        AppServices.router.partyCode = code
                    } else if let link = GufyLink.parse(url) {
                        AppServices.router.link = link
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    party.appActiveChanged(phase == .active)
                    friends.appActiveChanged(phase == .active)
                    listenAlong.appActiveChanged(phase == .active)
                    if phase == .background {
                        RunMarker.appWentToBackground(playing: player.isPlaying)
                        player.appWentToBackground()
                        listening.appBackgrounded()
                        account.flush()
                        settingsBackup.backUpIfChanged()
                    } else if phase == .active {
                        RunMarker.appBecameActive()
                        listening.flushSync()
                        WidgetSync.shared.appBecameActive()
                        mixes.refreshIfDue()
                        OwnMotionCoverStore.shared.refreshIfDue()
                        ArtStore.shared.refreshIfDue()
                        wake.syncWithSystem()
                        downloads.appBecameActive()
                        account.flush()
                    }
                }
        }
        // The system woke the app for finished background downloads.
        .backgroundTask(.urlSession(DownloadsModel.backgroundIdentifier)) {
            await saving.handleBackgroundEvents()
        }
    }

    // Navigation titles use the chosen look's fonts and text colour (they scale with Dynamic Type).
    static func setUpNavigationBarFonts() {
        let store = LookStore.shared
        let colour = UIColor(Velvet.Color.text)
        let small = navFont(store.font.text, size: 17, weight: .bold, bundled: "Manrope-Bold")
        let large = navFont(store.font.titles, size: 34, weight: .semibold, bundled: "Newsreader16pt-Medium")
        let smallAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small), .foregroundColor: colour]
        let largeAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large), .foregroundColor: colour]
        // New bars.
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = smallAttributes
        bar.largeTitleTextAttributes = largeAttributes
        // Bars already on screen: walk every window's screens and set them directly.
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                restyleBars(in: window.rootViewController, small: smallAttributes, large: largeAttributes)
            }
        }
    }

    private static func navFont(_ family: LookFamily, size: CGFloat, weight: UIFont.Weight, bundled: String) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        switch family {
        case .manrope, .newsreader:
            return UIFont(name: bundled, size: size) ?? system
        case .sf:
            return system
        case .sfRounded:
            return system.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? system
        case .newYork:
            return system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
        }
    }

    private static func restyleBars(in controller: UIViewController?, small: [NSAttributedString.Key: Any],
                                    large: [NSAttributedString.Key: Any]) {
        guard let controller = controller else { return }
        if let navigation = controller as? UINavigationController {
            navigation.navigationBar.titleTextAttributes = small
            navigation.navigationBar.largeTitleTextAttributes = large
        }
        for child in controller.children { restyleBars(in: child, small: small, large: large) }
        restyleBars(in: controller.presentedViewController, small: small, large: large)
    }
}
