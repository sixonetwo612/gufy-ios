import AppIntents
import SwiftUI

// Settings and debug tools: server, refresh, sign out, the phase 1 test tone and the log.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tone: TonePlayer
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var wake: WakeAlarmModel
    @EnvironmentObject private var account: GufyAccountModel
    @EnvironmentObject private var equalizer: EqualizerModel
    @EnvironmentObject private var automix: AutoMixModel
    @EnvironmentObject private var edgeViz: EdgeVizModel
    @EnvironmentObject private var downloads: DownloadsModel
    @AppStorage(DownloadQuality.storageKey) private var downloadQuality = DownloadQuality.original.rawValue
    @AppStorage(DownloadSettings.mobileDataKey) private var downloadMobileData = false
    @AppStorage(MobileDownloadQuality.storageKey) private var downloadMobileQuality = MobileDownloadQuality.same.rawValue
    @AppStorage(DownloadSettings.offlineKey) private var offlineMode = false
    @AppStorage(DownloadSettings.keepMasksKey) private var keepMasks = true
    @AppStorage(PlaybackQuality.storageKey) private var quality = PlaybackQuality.automatic.rawValue
    // Batch 9a
    @AppStorage(Batch9Keys.altCoverSeconds) private var altCoverSeconds = Batch9Keys.altCoverSecondsDefault
    @AppStorage(Batch9Keys.fireBadge) private var fireBadge = Batch9Keys.fireBadgeDefault
    @AppStorage(Batch9Keys.fanCounts) private var fanCounts = Batch9Keys.fanCountsDefault
    @AppStorage(Batch9Keys.alsoLike) private var alsoLike = Batch9Keys.alsoLikeDefault
    @AppStorage(ReleaseRadar.settingKey) private var releaseRadar = ReleaseRadar.settingDefault
    @AppStorage(Batch9Keys.sheetGifs) private var sheetGifs = Batch9Keys.sheetGifsDefault
    // Batch 9b
    @AppStorage(Batch9Keys.crossfeed) private var crossfeed = Batch9Keys.crossfeedDefault
    @AppStorage(Batch9Keys.crossfeedStrength) private var crossfeedStrength = Batch9Keys.crossfeedStrengthDefault
    @AppStorage(Batch9Keys.crossfeedHeadphonesOnly) private var crossfeedHeadphonesOnly = Batch9Keys.crossfeedHeadphonesOnlyDefault
    @AppStorage(Batch9Keys.soundbed) private var soundbed = Batch9Keys.soundbedDefault
    @AppStorage(Batch9Keys.soundbedKind) private var soundbedKind = Batch9Keys.soundbedKindDefault
    @AppStorage(Batch9Keys.soundbedMinutes) private var soundbedMinutes = Batch9Keys.soundbedMinutesDefault
    @AppStorage(Batch9Keys.rediscovery) private var rediscovery = Batch9Keys.rediscoveryDefault
    @AppStorage(Batch9Keys.moments) private var momentsShelf = Batch9Keys.momentsDefault
    @AppStorage(Batch9Keys.weatherMixes) private var weatherMixes = Batch9Keys.weatherMixesDefault
    // Batch 9e
    @AppStorage(Batch9Keys.beatPads) private var beatPads = Batch9Keys.beatPadsDefault
    @AppStorage(Batch9Keys.singRecord) private var singRecord = Batch9Keys.singRecordDefault
    @AppStorage(Batch9Keys.albumStory) private var albumStory = Batch9Keys.albumStoryDefault
    @AppStorage(Batch9Keys.storySeconds) private var storySeconds = Batch9Keys.storySecondsDefault
    @AppStorage(Batch9Keys.stepTempo) private var stepTempo = Batch9Keys.stepTempoDefault
    @AppStorage(Batch9Keys.stepHalfTime) private var stepHalfTime = Batch9Keys.stepHalfTimeDefault
    // Batch 9c
    @AppStorage(Batch9Keys.friendsShare) private var friendsShare = Batch9Keys.friendsShareDefault
    @AppStorage(Batch9Keys.friendsShelf) private var friendsShelf = Batch9Keys.friendsShelfDefault
    @AppStorage(Batch9Keys.blendsShelf) private var blendsShelf = Batch9Keys.blendsShelfDefault
    @AppStorage(Batch9Keys.beatReactions) private var beatReactions = Batch9Keys.beatReactionsDefault
    @AppStorage(GaplessRules.gaplessKey) private var gapless = true
    @AppStorage(GaplessRules.skipSilenceKey) private var skipSilence = true
    @AppStorage(SongsAhead.key) private var songsAhead = SongsAhead.standard
    @AppStorage(CrossfadeRules.key) private var crossfade = 0
    @AppStorage(PlaybackSpeed.key) private var speed = PlaybackSpeed.normal
    @AppStorage(PlaybackSpeed.keepPitchKey) private var keepPitch = false
    @AppStorage(LyricsSettings.onlineKey) private var lyricsOnline = true
    @AppStorage(SmartShuffleSetting.key) private var smartShuffle = true
    @AppStorage(MotionCoverCenter.settingKey) private var movingCovers = true
    @AppStorage("lock.fillScreen") private var fillLockScreen = true
    @AppStorage(NowPlayingBackground.key) private var npBackground = NowPlayingBackground.blur.rawValue
    @AppStorage(WordHighlight.key) private var wordHighlight = WordHighlight.timed.rawValue
    @AppStorage(Romanize.showKey) private var showSounds = true
    @AppStorage(NowPlayingLyricLine.key) private var npLyricLine = false
    @AppStorage(MilkShow.presetKey) private var milkPreset = MilkShow.shuffleValue
    @AppStorage(MilkShow.qualityKey) private var milkQuality = MilkQuality.medium.rawValue
    @AppStorage(MilkShow.changeEveryKey) private var milkChangeEvery = MilkShow.defaultChangeEvery
    @AppStorage(Screensaver.onKey) private var screensaverOn = true
    @AppStorage(Screensaver.onlyChargingKey) private var screensaverOnlyCharging = true
    @AppStorage(Screensaver.afterKey) private var screensaverAfter = Screensaver.defaultAfter
    @AppStorage(TVSettings.key) private var tvVisualizer = true
    @AppStorage(MilkDrops.settingKey) private var milkChangeOnDrop = true
    @AppStorage(WidgetSync.liveActivityKey) private var liveActivity = false
    @AppStorage(WidgetSync.liveActivityClosesOnPauseKey) private var liveActivityClosesOnPause = true
    @AppStorage(Batch8Keys.islandSleep) private var islandSleep = Batch8Keys.islandSleepDefault
    @AppStorage(Batch8Keys.islandUpNext) private var islandUpNext = Batch8Keys.islandUpNextDefault
    @AppStorage(Batch8Keys.islandLyric) private var islandLyric = Batch8Keys.islandLyricDefault
    @AppStorage(Batch8Keys.lockLyrics) private var lockLyrics = Batch8Keys.lockLyricsDefault
    @AppStorage(Batch8Keys.coverPulse) private var coverPulse = Batch8Keys.coverPulseDefault
    @AppStorage(Batch8Keys.upNextStrip) private var upNextStrip = Batch8Keys.upNextStripDefault
    @AppStorage(Batch8Keys.evenVolume) private var evenVolume = Batch8Keys.evenVolumeDefault
    @AppStorage(AutoplaySetting.key) private var autoplay = true
    @AppStorage(Batch8Keys.autoFavourites) private var autoFavourites = Batch8Keys.autoFavouritesDefault
    @AppStorage(Batch8Keys.keepRecent) private var keepRecent = Batch8Keys.keepRecentDefault
    @AppStorage(Batch8Keys.controlHaptics) private var controlHaptics = Batch8Keys.controlHapticsDefault
    @AppStorage(HeadGestureRules.settingKey) private var headGestures = HeadGestureRules.defaultOn
    @Environment(\.dismiss) private var dismiss
    @State private var showSearch = false

    // Version text, e.g. "v0.1.0 (build 12) abc1234".
    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let commit = info?["GufyCommit"] as? String ?? "?"
        return "v\(version) (build \(build)) \(commit)"
    }

    // The small line under "Wake-up alarm": when it rings next, or "Off".
    private var wakeSubtitle: String {
        guard let ring = wake.nextRing() else { return "Off" }
        return WakeAlarmText.untilText(from: Date(), to: ring)
    }

    // Where to scroll for a search result, or nil when that setting is not on this screen at all.
    // Shuffle and Shuffle favourites change the look by themselves.
    private var milkShuffles: Bool { milkPreset == MilkShow.shuffleValue || milkPreset == MilkFavourites.shuffleFavouritesValue }

    // A setting that is hidden right now (its parent switch is off) sends you to its parent row.
    private func jumpTarget(for entry: SettingsEntry) -> String? {
        switch entry.id {
        case "alarm.wake":
            return wake.isSupported ? entry.id : nil
        case "sound.crossfeedStrength", "sound.crossfeedHeadphones":
            return crossfeed ? entry.id : "sound.crossfeed"
        case "sleep.soundbedKind", "sleep.soundbedMinutes":
            return soundbed ? entry.id : "sleep.soundbed"
        case "daily.weather":
            return weatherMixes ? entry.id : "daily.weatherMixes"
        case "plex.refresh":
            return (!model.isFake && model.phase == .ready) ? entry.id : "plex.songs"
        case "downloads.mobileQuality":
            return downloadMobileData ? entry.id : "downloads.mobileData"
        case "plex.signout":
            return (!model.isFake && model.phase != .signedOut) ? entry.id : "plex.songs"
        case "widgets.pause", "widgets.islandSleep", "widgets.islandUpNext", "widgets.islandLyric", "widgets.lockLyrics":
            return liveActivity ? entry.id : "widgets.liveActivity"
        case "sound.gapless", "sound.style", "sound.mobileData":
            return automix.enabled ? entry.id : "sound.automix"
        case "sound.long":
            if !automix.enabled { return "sound.automix" }
            return automix.style.usesLongerBlendsSwitch ? entry.id : "sound.style"
        case "viz.changeEvery", "viz.changeOnDrop":
            return milkShuffles ? entry.id : "viz.preset"
        case "edge.neon":
            if edgeViz.settings.style == .off { return "edge.look" }
            return edgeViz.settings.colour == .neon ? entry.id : "edge.colour"
        case let id where id.hasPrefix("edge.") && id != "edge.look":
            return edgeViz.settings.style == .off ? "edge.look" : entry.id
        default:
            return entry.id
        }
    }

    // Scrolls to a row. The list builds rows lazily, so a far-away row may need a second try.
    private func scroll(to id: String, with proxy: ScrollViewProxy) {
        proxy.scrollTo(id, anchor: .top)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            withAnimation { proxy.scrollTo(id, anchor: .top) }
        }
    }

    var body: some View {
        let _ = MainThreadWatchdog.shared.countEvent("SettingsView.body")
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section {
                    if let server = model.server {
                        LabeledContent("Server", value: server.name)
                            .id("plex.server")
                        LabeledContent("Connection", value: server.remote ? "Over the internet" : "Home network")
                    } else {
                        Text("Not connected to a server")
                            .id("plex.server")
                    }
                    LabeledContent("Songs", value: "\(model.index.tracks.count)")
                        .id("plex.songs")
                    if !model.isFake && model.phase == .ready {
                        Button(action: { model.refresh() }) {
                            Text(model.isRefreshing ? "Refreshing…" : "Refresh library")
                        }
                        .disabled(model.isRefreshing)
                        .id("plex.refresh")
                    }
                    if !model.isFake && model.phase != .signedOut {
                        Button("Sign out", role: .destructive) {
                            model.signOut()
                            dismiss()
                        }
                        .id("plex.signout")
                    }
                } header: {
                    Text("Plex")
                }

                Section {
                    Picker("Streaming quality", selection: $quality) {
                        ForEach(PlaybackQuality.allCases, id: \.rawValue) { choice in
                            Text(choice.title).tag(choice.rawValue)
                        }
                    }
                    .accessibilityIdentifier("qualityPicker")
                    .id("playback.quality")
                    Toggle("Gapless playback", isOn: $gapless)
                        .accessibilityIdentifier("gaplessToggle")
                        .id("playback.gapless")
                        .onChange(of: gapless) { _, _ in player.playbackSettingsChanged() }
                    Toggle("Skip silence between songs", isOn: $skipSilence)
                        .disabled(!gapless)
                        .accessibilityIdentifier("skipSilenceToggle")
                        .id("playback.skipSilence")
                        .onChange(of: skipSilence) { _, _ in player.playbackSettingsChanged() }
                    Picker("Crossfade", selection: $crossfade) {
                        ForEach(CrossfadeRules.choices, id: \.self) { seconds in
                            Text(seconds == 0 ? "Off" : "\(seconds) s").tag(seconds)
                        }
                    }
                    .disabled(!gapless)
                    .accessibilityIdentifier("crossfadePicker")
                    .id("playback.crossfade")
                    .onChange(of: crossfade) { _, _ in player.playbackSettingsChanged() }
                    Picker("Speed", selection: $speed) {
                        ForEach(PlaybackSpeed.choices, id: \.self) { choice in
                            Text(PlaybackSpeed.label(choice)).tag(choice)
                        }
                    }
                    .accessibilityIdentifier("speedPicker")
                    .id("playback.speed")
                    .onChange(of: speed) { _, _ in player.speedChanged() }
                    Toggle("Keep pitch", isOn: $keepPitch)
                        .disabled(speed == PlaybackSpeed.normal)
                        .accessibilityIdentifier("keepPitchToggle")
                        .id("playback.keepPitch")
                        .onChange(of: keepPitch) { _, _ in player.speedChanged() }
                    Picker("Songs kept ready", selection: $songsAhead) {
                        ForEach(SongsAhead.choices, id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .accessibilityIdentifier("songsAheadPicker")
                    .id("playback.songsAhead")
                    .onChange(of: songsAhead) { _, _ in player.playbackSettingsChanged() }
                    Toggle("Even volume", isOn: $evenVolume)
                        .accessibilityIdentifier("evenVolumeToggle")
                        .accessibilityHint("Makes loud and quiet songs play at about the same volume.")
                        .id("playback.evenVolume")
                    Toggle("Autoplay", isOn: $autoplay)
                        .accessibilityIdentifier("autoplayToggle")
                        .accessibilityHint("When the queue ends, keep going with songs that fit.")
                        .id("playback.autoplay")
                    NavigationLink("Held back") { HeldBackView() }
                        .accessibilityIdentifier("heldBackLink")
                        .id("playback.heldBack")
                } header: {
                    Text("Playback")
                } footer: {
                    Text("Automatic plays the original on Wi-Fi, high quality (320 kbps) on mobile data, and a smaller version in Low Data Mode.\n\nGapless playback starts the next song the moment this one ends. Skip silence cuts the quiet at the end and start of songs, but never between neighbouring album tracks. Songs kept ready are downloaded ahead of time: more songs use more storage and, away from Wi-Fi, more mobile data. In Low Data Mode only 2 are kept.\n\nCrossfade blends the end of a song into the next one when AutoMix has no mix for the change; neighbouring album tracks are never crossfaded. Speed plays everything slower or faster; the pitch follows the speed unless Keep pitch is on.\n\nEven volume turns loud songs down and quiet songs up a little, so every song plays about as loud.\n\nAutoplay: when the queue ends, keep going with songs that fit.")
                        .footerText()
                }

                Section {
                    Picker("Download quality", selection: $downloadQuality) {
                        ForEach(DownloadQuality.allCases) { choice in
                            Text(choice.title).tag(choice.rawValue)
                        }
                    }
                    .accessibilityIdentifier("downloadQualityPicker")
                    .id("downloads.quality")
                    .onChange(of: downloadQuality) { _, _ in downloads.settingsChanged() }
                    Toggle("Use mobile data", isOn: $downloadMobileData)
                        .accessibilityIdentifier("downloadMobileDataToggle")
                        .id("downloads.mobileData")
                        .onChange(of: downloadMobileData) { _, _ in downloads.settingsChanged() }
                    if downloadMobileData {
                        Picker("Download quality on mobile data", selection: $downloadMobileQuality) {
                            ForEach(MobileDownloadQuality.allCases) { choice in
                                Text(choice.title).tag(choice.rawValue)
                            }
                        }
                        .accessibilityIdentifier("downloadMobileQualityPicker")
                        .id("downloads.mobileQuality")
                        .onChange(of: downloadMobileQuality) { _, _ in downloads.settingsChanged() }
                    }
                    Toggle("Offline mode", isOn: $offlineMode)
                        .accessibilityIdentifier("offlineToggle")
                        .id("downloads.offline")
                        .onChange(of: offlineMode) { _, _ in downloads.settingsChanged() }
                    Toggle("Keep stem mixer data", isOn: $keepMasks)
                        .accessibilityIdentifier("keepMasksToggle")
                        .id("downloads.keepMasks")
                        .onChange(of: keepMasks) { _, _ in downloads.settingsChanged() }
                    Toggle("Download liked songs", isOn: $autoFavourites)
                        .accessibilityIdentifier("autoFavouritesToggle")
                        .accessibilityHint("Keeps your liked songs on this phone for offline play.")
                        .id("downloads.autoFavourites")
                        .onChange(of: autoFavourites) { _, _ in downloads.settingsChanged() }
                    Picker("Keep recent songs offline", selection: $keepRecent) {
                        ForEach(Batch8Keys.keepRecentChoices, id: \.self) { count in
                            Text(count == 0 ? "Off" : "Last \(count)").tag(count)
                        }
                    }
                    .accessibilityIdentifier("keepRecentPicker")
                    .accessibilityHint("Keeps your most recently played songs on this phone.")
                    .id("downloads.keepRecent")
                    .onChange(of: keepRecent) { _, _ in downloads.settingsChanged() }
                    NavigationLink {
                        DownloadsView()
                    } label: {
                        LabeledContent("Downloaded music", value: DownloadPlan.sizeText(downloads.totalBytes))
                    }
                    .accessibilityIdentifier("downloadedMusicLink")
                    .id("downloads.music")
                    NavigationLink {
                        StorageView()
                    } label: {
                        Text("Storage")
                    }
                    .accessibilityIdentifier("storageLink")
                    .id("downloads.storage")
                } header: {
                    Text("Downloads")
                } footer: {
                    Text("Offline mode plays only music on this phone. Downloads never use Low Data Mode. Liked songs and recent songs are downloaded by themselves when those are on, and removed again when no longer liked or recent. Keep stem mixer data lets the stem mixer work offline and adds a few MB per song (needs your Gufy server sign-in).")
                        .footerText()
                }

                Section {
                    Toggle("Moving covers", isOn: $movingCovers)
                        .accessibilityIdentifier("movingCoversToggle")
                        .id("covers.moving")
                        .onChange(of: movingCovers) { _, _ in
                            MotionCoverCenter.shared.settingChanged()
                            downloads.settingsChanged()   // kept moving covers of downloads follow this switch
                        }
                    Toggle("Fill the lock screen", isOn: $fillLockScreen)
                        .accessibilityIdentifier("fillLockScreenToggle")
                        .id("covers.fillLock")
                        .onChange(of: fillLockScreen) { _, _ in downloads.settingsChanged() }
                    Picker("Now Playing background", selection: $npBackground) {
                        Text("Cover blur").tag(NowPlayingBackground.blur.rawValue)
                        Text("Black").tag(NowPlayingBackground.black.rawValue)
                    }
                    .accessibilityIdentifier("nowPlayingBackgroundPicker")
                    .id("covers.background")
                    Picker("Alternate covers", selection: $altCoverSeconds) {
                        ForEach(Batch9Keys.altCoverChoices, id: \.self) { seconds in
                            Text(seconds == 0 ? "Off" : "Every \(seconds) s").tag(seconds)
                        }
                    }
                    .accessibilityIdentifier("altCoverSecondsPicker")
                    .id("covers.altSeconds")
                } header: {
                    Text("Covers")
                } footer: {
                    Text("Album covers that Apple Music animates move in the app, even with Reduce Motion on. New ones download only on Wi-Fi. Paused in Low Power Mode.\n\nMoving lock screen covers need iOS 26, Auto-Play Animated Images on (Settings › Accessibility › Motion), and Low Power Mode and Low Data Mode off.\n\nThe Now Playing background is a soft blur of the cover that drifts slowly while music plays (still when paused or in Low Power Mode). Black is pure black, best for OLED screens.\n\nAlternate covers: add pictures to an album from its page; they take turns with the cover.")
                        .footerText()
                }

                Section {
                    NavigationLink("Trackers") { TrackerSettingsView() }
                        .accessibilityIdentifier("trackersLink")
                        .id("trackers.open")
                    Toggle("Moving tracker tiles", isOn: $sheetGifs)
                        .accessibilityIdentifier("sheetGifsToggle")
                        .id("trackers.gifs")
                    Toggle("Fire on hot songs", isOn: $fireBadge)
                        .accessibilityIdentifier("fireBadgeToggle")
                        .id("artists.fire")
                    Toggle("Fan counts", isOn: $fanCounts)
                        .accessibilityIdentifier("fanCountsToggle")
                        .id("artists.fans")
                    Toggle("Fans also like", isOn: $alsoLike)
                        .accessibilityIdentifier("alsoLikeToggle")
                        .id("artists.alsoLike")
                    Toggle("Release radar", isOn: $releaseRadar)
                        .accessibilityIdentifier("releaseRadarToggle")
                        .id("artists.releaseRadar")
                } header: {
                    Text("Artists and trackers")
                } footer: {
                    Text("Trackers are public Google Sheets that list an artist's songs by era, with leaks and news. Fire marks the server's most played songs of the last 30 days. Fan counts and Fans also like come from Deezer. Music videos on artist pages come from Apple; turning both of those off stops them too. Release radar asks MusicBrainz about the artists you play most.")
                        .footerText()
                }

                // Batch 9b
                Section {
                    NavigationLink("Import a playlist") { ImportPlaylistView() }
                        .accessibilityIdentifier("importPlaylistLink")
                        .id("import.playlist")
                    NavigationLink("Import listening history") { ImportHistoryView() }
                        .accessibilityIdentifier("importHistoryLink")
                        .id("import.history")
                } header: {
                    Text("Import")
                } footer: {
                    Text("Playlists from Spotify, Apple Music, YouTube Music (via a converter), M3U or a plain list of songs become Plex playlists. Listening history from Spotify, Last.fm or ListenBrainz joins your stats; only songs in your library count.")
                        .footerText()
                }

                Section {
                    Toggle("Crossfeed", isOn: $crossfeed)
                        .accessibilityIdentifier("crossfeedToggle")
                        .id("sound.crossfeed")
                    if crossfeed {
                        Picker("Crossfeed strength", selection: $crossfeedStrength) {
                            ForEach(CrossfeedMath.strengths.indices, id: \.self) { i in
                                Text(CrossfeedMath.strengthLabels[i]).tag(CrossfeedMath.strengths[i])
                            }
                        }
                        .accessibilityIdentifier("crossfeedStrengthPicker")
                        .id("sound.crossfeedStrength")
                        Toggle("Only on headphones", isOn: $crossfeedHeadphonesOnly)
                            .accessibilityIdentifier("crossfeedHeadphonesToggle")
                            .id("sound.crossfeedHeadphones")
                    }
                    Toggle("Sleep soundbed", isOn: $soundbed)
                        .accessibilityIdentifier("soundbedToggle")
                        .id("sleep.soundbed")
                    if soundbed {
                        Picker("Soundbed sound", selection: $soundbedKind) {
                            ForEach(SoundbedKind.allCases) { kind in Text(kind.label).tag(kind.rawValue) }
                        }
                        .accessibilityIdentifier("soundbedKindPicker")
                        .id("sleep.soundbedKind")
                        Picker("Soundbed length", selection: $soundbedMinutes) {
                            ForEach(Batch9Keys.soundbedMinuteChoices, id: \.self) { m in Text("\(m) min").tag(m) }
                        }
                        .accessibilityIdentifier("soundbedMinutesPicker")
                        .id("sleep.soundbedMinutes")
                    }
                } header: {
                    Text("Headphones and sleep")
                } footer: {
                    Text("Crossfeed mixes a little of each side into the other, so music on headphones sounds more like speakers. Sleep soundbed: when the sleep timer ends, the last song melts into rain or soft noise, which then fades away.")
                        .footerText()
                }

                // Batch 9d
                Section {
                    Toggle("Daily rediscovery", isOn: $rediscovery)
                        .accessibilityIdentifier("rediscoveryToggle")
                        .id("daily.rediscovery")
                    Toggle("Weather and time mixes", isOn: $weatherMixes)
                        .accessibilityIdentifier("weatherMixesToggle")
                        .id("daily.weatherMixes")
                    if weatherMixes {
                        NavigationLink("Weather") { WeatherSettingsView() }
                            .accessibilityIdentifier("weatherSettingsLink")
                            .id("daily.weather")
                    }
                    Toggle("Moments on Home", isOn: $momentsShelf)
                        .accessibilityIdentifier("momentsToggle")
                        .id("daily.moments")
                } header: {
                    Text("Daily and share")
                } footer: {
                    Text("Daily rediscovery brings back one song you loved and stopped playing. Weather and time mixes pick songs by mood for the time of day, and for the weather when you choose a place (only a rough position is sent to Open-Meteo). Save a moment from Now Playing to keep 15 seconds of a song and share it as a video.")
                        .footerText()
                }

                // Batch 9e
                Section {
                    Toggle("Beat pads", isOn: $beatPads)
                        .accessibilityIdentifier("beatPadsToggle")
                        .id("play.beatPads")
                    Toggle("Sing and record", isOn: $singRecord)
                        .accessibilityIdentifier("singRecordToggle")
                        .id("play.singRecord")
                    Toggle("Album story mode", isOn: $albumStory)
                        .accessibilityIdentifier("albumStoryToggle")
                        .id("play.albumStory")
                    if albumStory {
                        Picker("Story card time", selection: $storySeconds) {
                            ForEach(Batch9Keys.storySecondChoices, id: \.self) { Text("\($0) s").tag($0) }
                        }
                        .accessibilityIdentifier("storySecondsPicker")
                        .id("play.storySeconds")
                    }
                    Toggle("Step tempo", isOn: $stepTempo)
                        .accessibilityIdentifier("stepTempoToggle")
                        .id("play.stepTempo")
                    if stepTempo {
                        Toggle("Count half-speed songs", isOn: $stepHalfTime)
                            .accessibilityIdentifier("stepHalfTimeToggle")
                            .id("play.stepHalfTime")
                    }
                } header: {
                    Text("Play and make")
                } footer: {
                    Text("Beat pads loop and jump the song on its beats. Sing and record keeps your voice over the song (use headphones); takes stay on this phone until you share them. Album story mode shows a short card about each song. Step tempo picks songs that match your walking or running pace (uses Motion and Fitness).")
                        .footerText()
                }

                // Batch 9c
                Section {
                    NavigationLink("Friends") { FriendsListView() }
                        .accessibilityIdentifier("friendsListLink")
                        .id("friends.list")
                    Toggle("Share what I'm playing", isOn: $friendsShare)
                        .accessibilityIdentifier("friendsShareToggle")
                        .id("friends.share")
                        .onChange(of: friendsShare) { _, on in
                            NotificationCenter.default.post(name: .friendsShareChanged, object: on)
                        }
                    Toggle("Friends on Home", isOn: $friendsShelf)
                        .accessibilityIdentifier("friendsShelfToggle")
                        .id("friends.shelf")
                    Toggle("Blends on Home", isOn: $blendsShelf)
                        .accessibilityIdentifier("blendsShelfToggle")
                        .id("friends.blends")
                    Toggle("Reactions on the beat", isOn: $beatReactions)
                        .accessibilityIdentifier("beatReactionsToggle")
                        .id("friends.beatReactions")
                } header: {
                    Text("Friends")
                } footer: {
                    Text("Friends are people on your Gufy server. Add them by their exact username. While sharing is on, friends you follow see the song you play now (it is forgotten 2 minutes after you stop). Listen along plays a friend's song from your own library, in time with them. A blend mixes your tastes and changes once a week.")
                        .footerText()
                }

                Section {
                    NavigationLink("Looks") { LooksSettingsView() }
                        .accessibilityIdentifier("looksLink")
                        .id("looks.open")
                } header: {
                    Text("Looks")
                } footer: {
                    Text("Theme colours, font, flat mode, the app icon, an app that takes the playing cover's colour, and sideways Now Playing.")
                        .footerText()
                }

                Section {
                    Toggle("Smart shuffle", isOn: $smartShuffle)
                        .accessibilityIdentifier("smartShuffleToggle")
                        .id("shuffle.smart")
                } header: {
                    Text("Shuffle")
                } footer: {
                    Text("Smart shuffle avoids the same artist twice in a row, plays songs you heard in the last two days later, and picks your liked songs a little more often. Turn it off for a plain random shuffle.")
                        .footerText()
                }

                Section {
                    ShortcutsLink()
                        .accessibilityIdentifier("shortcutsLink")
                        .id("siri.shortcuts")
                } header: {
                    Text("Siri and Shortcuts")
                } footer: {
                    Text("Say “Shuffle my music in Gufy”, or make your own in the Shortcuts app.")
                        .footerText()
                }

                Section {
                    Toggle("Gufy player on lock screen and Dynamic Island", isOn: $liveActivity)
                        .accessibilityIdentifier("liveActivityToggle")
                        .id("widgets.liveActivity")
                        .onChange(of: liveActivity) { _, _ in
                            WidgetSync.shared.liveActivitySettingChanged()
                        }
                    if liveActivity {
                        Toggle("Close it when paused", isOn: $liveActivityClosesOnPause)
                            .accessibilityIdentifier("liveActivityPauseToggle")
                            .id("widgets.pause")
                            .onChange(of: liveActivityClosesOnPause) { _, _ in
                                WidgetSync.shared.liveActivityCloseSettingChanged()
                            }
                        Toggle("Sleep timer in the island", isOn: $islandSleep)
                            .accessibilityIdentifier("islandSleepToggle")
                            .accessibilityHint("Shows the sleep timer countdown in the Dynamic Island.")
                            .id("widgets.islandSleep")
                            .onChange(of: islandSleep) { _, _ in WidgetSync.shared.islandOptionsChanged() }
                        Toggle("Up next in the island", isOn: $islandUpNext)
                            .accessibilityIdentifier("islandUpNextToggle")
                            .accessibilityHint("Shows the next song in the Dynamic Island.")
                            .id("widgets.islandUpNext")
                            .onChange(of: islandUpNext) { _, _ in WidgetSync.shared.islandOptionsChanged() }
                        Toggle("Lyric line in the island", isOn: $islandLyric)
                            .accessibilityIdentifier("islandLyricToggle")
                            .accessibilityHint("Shows the current lyric line in the Dynamic Island.")
                            .id("widgets.islandLyric")
                            .onChange(of: islandLyric) { _, _ in WidgetSync.shared.islandOptionsChanged() }
                        Toggle("Lyrics on the lock screen", isOn: $lockLyrics)
                            .accessibilityIdentifier("lockLyricsToggle")
                            .accessibilityHint("Shows the current lyric line on the lock screen.")
                            .id("widgets.lockLyrics")
                            .onChange(of: lockLyrics) { _, _ in WidgetSync.shared.islandOptionsChanged() }
                    }
                    NavigationLink("Widget preview") { WidgetPreviewView() }
                        .accessibilityIdentifier("widgetPreviewLink")
                        .id("widgets.preview")
                } header: {
                    Text("Widgets")
                } footer: {
                    Text("Add the Gufy widgets from the home screen, lock screen or Control Center. This page shows how they look. The Gufy player always shows on the lock screen and in the Dynamic Island together; iOS cannot split them. When off, the iPhone's own player is used, and it leaves the Dynamic Island by itself after you pause.")
                        .footerText()
                }

                Section {
                    Toggle("Cover pulses on the beat", isOn: $coverPulse)
                        .accessibilityIdentifier("coverPulseToggle")
                        .accessibilityHint("Makes the cover gently pulse on the beat of the song.")
                        .id("np.coverPulse")
                    Toggle("Up next strip", isOn: $upNextStrip)
                        .accessibilityIdentifier("upNextStripToggle")
                        .accessibilityHint("Shows the next songs under the player controls.")
                        .id("np.upNextStrip")
                    Toggle("Haptics on buttons", isOn: $controlHaptics)
                        .accessibilityIdentifier("controlHapticsToggle")
                        .accessibilityHint("Gives a light tap when you press the player buttons.")
                        .id("np.controlHaptics")
                    Toggle("Nod to like, shake to skip", isOn: $headGestures)
                        .accessibilityIdentifier("headGesturesSwitch")
                        .accessibilityHint("With AirPods: nod to like the song, shake your head to skip it.")
                        .id("np.headGestures")
                } header: {
                    Text("Now Playing")
                } footer: {
                    Text("With AirPods: nod to like the song, shake your head to skip it. The cover pulse follows the song's beat. The up next strip shows the next songs under the controls. Haptics on buttons gives a light tap when you press play, skip and the other player buttons.")
                        .footerText()
                }

                Section {
                    Toggle("Find lyrics online", isOn: $lyricsOnline)
                        .accessibilityIdentifier("lyricsOnlineToggle")
                        .id("lyrics.online")
                    Toggle("Lyric line under the song", isOn: $npLyricLine)
                        .accessibilityIdentifier("lyricLineToggle")
                        .id("lyrics.line")
                    LyricsTextSettingsRows()
                    Picker("Word highlight", selection: $wordHighlight) {
                        ForEach(WordHighlight.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .accessibilityIdentifier("lyricsWordHighlightPicker")
                    .id("lyrics.wordHighlight")
                    Toggle("Show how it sounds", isOn: $showSounds)
                        .accessibilityIdentifier("lyricsSoundsToggle")
                        .accessibilityHint("Shows lyrics in other alphabets in Latin letters under each line.")
                        .id("lyrics.sounds")
                } header: {
                    Text("Lyrics")
                } footer: {
                    Text("Lyrics saved on your Plex server are always used. When this is on, a song with none there is looked up on lrclib.net, which is sent only its artist, title, album and length. The lyric line shows the current line of timed lyrics in small text under the song title on Now Playing. Show how it sounds writes lyrics in other alphabets, such as Japanese or Russian, in Latin letters under each line.")
                        .footerText()
                }

                Section {
                    Button(action: {
                        player.pause()
                        tone.toggle()
                    }) {
                        Text(tone.isPlaying ? "Pause test tone" : "Play test tone")
                    }
                    .accessibilityIdentifier("playButton")
                    .id("tone.play")
                } header: {
                    Text("Test tone")
                }

                Section {
                    Text(versionLine)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("versionLine")
                        .id("about.version")
                    ShareLink("Share log", item: Log.shared.fileURL)
                        .id("about.log")
                } header: {
                    Text("About")
                }

                if wake.isSupported {
                    Section {
                        NavigationLink {
                            WakeAlarmView()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Wake-up alarm")
                                Text(wakeSubtitle)
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .accessibilityIdentifier("wakeAlarmLink")
                        .id("alarm.wake")
                    } header: {
                        Text("Alarm")
                    } footer: {
                        Text("Wake up to a clip of your own music. The music keeps going after you tap Stop.")
                            .footerText()
                    }
                }

                // Phase 6: new rows go at the end so the test tone button stays on the first screen for the UI tests.
                Section {
                    NavigationLink {
                        EqualizerView()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Equalizer")
                            Text(equalizer.summary)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                    .accessibilityIdentifier("equalizerLink")
                    .id("sound.equalizer")
                    Toggle("AutoMix", isOn: $automix.enabled)
                        .accessibilityIdentifier("automixToggle")
                        .id("sound.automix")
                    if automix.enabled {
                        Toggle("Keep albums gapless", isOn: $automix.gapless)
                            .accessibilityIdentifier("automixGaplessToggle")
                            .id("sound.gapless")
                        Picker("Style", selection: $automix.style) {
                            ForEach(AutoMixStyle.allCases) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        .accessibilityIdentifier("automixStylePicker")
                        .id("sound.style")
                        Text(automix.style.summary)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        // DJ is always long, so the switch is not shown for it.
                        if automix.style.usesLongerBlendsSwitch {
                            Toggle("Longer blends", isOn: $automix.longBlends)
                                .accessibilityIdentifier("automixLongToggle")
                                .id("sound.long")
                            Text("Only when a song ends without vocals.")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        Toggle("Use on mobile data", isOn: $automix.mobileData)
                            .accessibilityIdentifier("automixMobileDataToggle")
                            .id("sound.mobileData")
                    }
                } header: {
                    Text("Sound")
                } footer: {
                    Text("AutoMix blends the end of a song into the next one. The blends are made by your Gufy server, on Wi-Fi unless you allow mobile data (each blend is about 7-20 MB), and you need to be signed in to it with the right to analyse songs.")
                        .footerText()
                }

                EdgeVizSettingsSection()

                Section {
                    Picker("Preset", selection: $milkPreset) {
                        Text("Shuffle").tag(MilkShow.shuffleValue)
                        Text("Shuffle favourites").tag(MilkFavourites.shuffleFavouritesValue)
                        ForEach(MilkEngine.presets, id: \.name) { preset in
                            Text(preset.name).tag(preset.name)
                        }
                    }
                    .accessibilityIdentifier("milkPresetPicker")
                    .id("viz.preset")
                    Picker("Quality", selection: $milkQuality) {
                        ForEach(MilkQuality.allCases, id: \.self) { quality in
                            Text(quality.displayName).tag(quality.rawValue)
                        }
                    }
                    .accessibilityIdentifier("milkQualityPicker")
                    .id("viz.quality")
                    if milkShuffles {
                        Picker("Change every", selection: $milkChangeEvery) {
                            ForEach(MilkShow.changeEveryChoices, id: \.self) { seconds in
                                Text("\(seconds) seconds").tag(seconds)
                            }
                        }
                        .accessibilityIdentifier("milkChangeEveryPicker")
                        .id("viz.changeEvery")
                        Toggle("Change look on the drop", isOn: $milkChangeOnDrop)
                            .accessibilityIdentifier("milkChangeOnDropToggle")
                            .id("viz.changeOnDrop")
                    }
                } header: {
                    Text("Full-screen visualizer")
                } footer: {
                    Text("Open it with the wave button on Now Playing. Tap to show the buttons, swipe to change the look, and tap the star to keep a look as a favourite (choose Shuffle favourites to see only those). With a song map from your Gufy server, the look can change on the drop. Lower quality saves battery.")
                        .footerText()
                }

                Section {
                    Toggle("Show screensaver", isOn: $screensaverOn)
                        .accessibilityIdentifier("screensaverOnToggle")
                        .id("screensaver.on")
                    Toggle("Only while charging", isOn: $screensaverOnlyCharging)
                        .accessibilityIdentifier("screensaverChargingToggle")
                        .id("screensaver.charging")
                    Picker("Start after", selection: $screensaverAfter) {
                        ForEach(Screensaver.afterChoices, id: \.self) { minutes in
                            Text(minutes == 1 ? "1 minute" : "\(minutes) minutes").tag(minutes)
                        }
                    }
                    .accessibilityIdentifier("screensaverAfterPicker")
                    .id("screensaver.after")
                    Toggle("Visualizer on TV", isOn: $tvVisualizer)
                        .accessibilityIdentifier("tvVisualizerToggle")
                        .id("tv.visualizer")
                } header: {
                    Text("Screensaver")
                } footer: {
                    Text("While music plays and nobody touches the phone, the full-screen visualizer fills the screen; tap to come back. The screen stays awake only while this can happen. \"Visualizer on TV\" shows the visualizer on a TV connected by AirPlay mirroring or a cable.")
                        .footerText()
                }

                Section {
                    NavigationLink {
                        GufyAccountView()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Gufy server")
                            Text(account.statusText)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                    .accessibilityIdentifier("gufyAccountLink")
                    .id("server.gufy")
                    NavigationLink {
                        SettingsBackupView()
                    } label: {
                        Text("Back up settings")
                    }
                    .accessibilityIdentifier("settingsBackupLink")
                    .id("server.backup")
                } header: {
                    Text("Your server")
                } footer: {
                    Text("Sign in to your own Gufy server to keep your listening history there and, later, for AutoMix.")
                        .footerText()
                }
            }
            .navigationTitle("Settings")
            .onAppear { SettingsOpenTiming.mark("appeared") }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: {
                        if showSearch { showSearch = false } else { SettingsOpenTiming.mark("search tapped"); showSearch = true }
                    }) {
                        Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                    }
                    .accessibilityLabel(showSearch ? "Close search" : "Search settings")
                    .accessibilityIdentifier(showSearch ? "settingsSearchClose" : "settingsSearchButton")
                }
            }
            // Search shows in place, over this page. A pushed search page looped layout of the whole sheet
            // on CI for up to 92 s: both pages and the bar (large vs inline title) re-laid every cycle
            // during the push (TODO.md, CI notes).
            .overlay {
                if showSearch {
                    SettingsSearchView(resolve: { jumpTarget(for: $0) }) { target in
                        showSearch = false
                        DispatchQueue.main.async { scroll(to: target, with: proxy) }
                    }
                }
            }
            }
        }
    }
}
