import SwiftUI
import UIKit

// The full player, art first. The cover fills the screen's width from the very top and melts
// into a soft blurred background; under it: the song, a progress bar shaped like the song,
// back / play / next, and one row of small icons (lyrics, queue, visualizer, more).
// There is no Done button: pull the page down to close it (or use VoiceOver's escape gesture).
struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var karaoke: KaraokeModel
    @EnvironmentObject private var stemMixer: StemMixerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @EnvironmentObject private var equalizer: EqualizerModel
    @AppStorage(NowPlayingBackground.key) private var backgroundSetting = NowPlayingBackground.blur.rawValue
    @AppStorage(NowPlayingLyricLine.key) private var showLyricLine = false
    @AppStorage(NowPlayingSideways.key) private var sideways = true
    @State private var layoutSideways = false   // the layout in use now (the sheets need to know)

    // Closes the page (the owner of the page removes it).
    let close: () -> Void
    // Looks as themes: holding the background for half a second opens the quick-swap screen (nil = no hold).
    var openSwap: (() -> Void)? = nil

    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var showKaraoke = false
    @State private var showStemMixer = false
    @State private var showSongInfo = false
    @State private var showMilk = false
    @State private var showMore = false
    @State private var showBeatPads = false    // Batch 9e
    @State private var showSingRecord = false  // Batch 9e
    @State private var afterMore: MoreChoice?
    @State private var skipTick = 0
    @State private var scrubbing = false
    @State private var coverShift: CGFloat = 0   // the cover slides sideways with a swipe (skip)
    @AppStorage(Batch8Keys.coverPulse) private var coverPulse = Batch8Keys.coverPulseDefault
    @AppStorage(Batch8Keys.upNextStrip) private var upNextStrip = Batch8Keys.upNextStripDefault
    @State private var coverBusy = false      // two fingers are pinching the cover
    @State private var feelBeat = false       // "Feel the beat": off again whenever this page closes
    @State private var viewing: Track?        // the cover shown full size
    @State private var sharing: Track?        // the song being shared
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    // What the "More" sheet can open next (it closes first, then this opens).
    enum MoreChoice { case songInfo, karaoke, mixer, beatPads, singRecord }

    var body: some View {
        let track = player.currentTrack
        CoverTintReader(thumb: track?.thumb, title: track?.album ?? "") { tint in
            screen(track: track, tint: tint)
        }
    }

    // The Up next strip: the option is on and there is a song after this one (upright layout only).
    private var showUpNext: Bool {
        upNextStrip && !player.queue.upcoming.isEmpty
    }

    private func screen(track: Track?, tint: RGBColor?) -> some View {
        let accent = Velvet.Color.accent(tint)
        return GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let isSide = NowPlayingSideways.isSideways(width: width, height: height)
            Group {
                if isSide {
                    sidewaysLayout(track: track, tint: tint, accent: accent, width: width, height: height)
                } else {
                    portraitLayout(track: track, tint: tint, accent: accent, width: width, height: height)
                }
            }
            .onChange(of: isSide, initial: true) { _, now in layoutSideways = now }
        }
        .ignoresSafeArea()
        .background(Color.black)
        .pullDownToClose(blocked: Binding(get: { scrubbing || coverBusy }, set: { _ in }), close: close)
        .modifier(BeatTaps(on: $feelBeat))
        .nowPlayingUndoBanner()
        .accessibilityAddTraits(.isModal)
        .onAppear { OrientationLock.allowSideways(sideways) }
        .onDisappear { OrientationLock.allowSideways(false) }
        .onChange(of: sideways) { _, newValue in OrientationLock.allowSideways(newValue) }
        .tint(accent)
        .overlay(alignment: .top) { StoryOverlay() }   // Batch 9e: album story cards
        .overlay { ReactionOverlay() }                 // Batch 9c: friends' reactions while listening along
        .modifier(NowPlayingSheets(
            showQueue: $showQueue, showSongInfo: $showSongInfo, showKaraoke: $showKaraoke,
            showStemMixer: $showStemMixer, showMilk: $showMilk,
            showLyrics: Binding(get: { showLyrics && !layoutSideways }, set: { showLyrics = $0 }),
            showMore: $showMore, afterMore: $afterMore,
            showBeatPads: $showBeatPads, showSingRecord: $showSingRecord))
        .fullScreenCover(item: $viewing) { track in
            CoverViewer(track: track, close: { viewing = nil })
                .environmentObject(model)
        }
        .sheet(item: $sharing) { track in
            SongShareSheet(track: track)
                .environmentObject(model)
        }
    }

    // The upright layout, exactly as it always was.
    private func portraitLayout(track: Track?, tint: RGBColor?, accent: Color,
                                width: CGFloat, height: CGFloat) -> some View {
        let bottomInset = Self.safeInsets.bottom
        // The cover is as wide as the screen; on a short phone it is cropped so the controls still fit.
        let stripHeight: CGFloat = showUpNext ? 76 : 0   // the Up next strip takes room from the cover
        let artHeight = min(width, max(height - 400 - stripHeight, width * 0.6))
        return ZStack(alignment: .top) {
            background(track: track)
            if let track = track {
                art(track: track, tint: tint, width: width, height: artHeight)
                VStack(spacing: 0) {
                    titleBlock(track: track, accent: accent)
                    Spacer(minLength: 8)
                    SongShapeBar(scrubbing: $scrubbing, accent: accent)
                    Spacer(minLength: 8)
                    transport
                    if let message = player.errorMessage {
                        Text(message)
                            .font(Velvet.Font.medium(13, relativeTo: .footnote))
                            .foregroundColor(.red)
                            .padding(.top, 6)
                    }
                    Spacer(minLength: 8)
                    iconRow(accent: accent)
                    if showUpNext {
                        UpNextStrip().padding(.top, 10)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, artHeight - 28)
                .padding(.bottom, bottomInset + 6)
                .frame(width: width, height: height, alignment: .top)
            } else {
                Text("Nothing is playing.")
                    .foregroundColor(Velvet.Color.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            closeButtons
        }
        .frame(width: width, height: height, alignment: .top)
    }

    // The sideways layout: cover (or lyrics) on the left; song, scrubber and controls on the right.
    private func sidewaysLayout(track: Track?, tint: RGBColor?, accent: Color,
                                width: CGFloat, height: CGFloat) -> some View {
        let insets = Self.safeInsets
        let edge: CGFloat = 16
        let leftPad = max(insets.left, edge)
        let rightPad = max(insets.right, edge)
        let vPad = max(insets.bottom, edge) + 4
        let side = max(min(height - 2 * vPad, width * 0.5), 0)
        let rightWidth = max(width - leftPad - side - 24 - rightPad, 0)
        return ZStack(alignment: .topLeading) {
            background(track: track)
            if let track = track {
                HStack(spacing: 24) {
                    Group {
                        if showLyrics {
                            // Lyrics take the cover's place.
                            LyricsView(close: { showLyrics = false })
                                .clipShape(RoundedRectangle(cornerRadius: Velvet.Shape.cover, style: .continuous))
                        } else {
                            sidewaysCover(track: track, tint: tint, side: side)
                        }
                    }
                    .frame(width: side, height: side)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        titleBlock(track: track, accent: accent)
                        Spacer(minLength: 8)
                        SongShapeBar(scrubbing: $scrubbing, accent: accent)
                        Spacer(minLength: 8)
                        transport
                        if let message = player.errorMessage {
                            Text(message)
                                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                                .foregroundColor(.red)
                                .padding(.top, 6)
                        }
                        Spacer(minLength: 8)
                        iconRow(accent: accent)
                        Spacer(minLength: 0)
                    }
                    .frame(width: rightWidth)
                }
                .padding(.leading, leftPad)
                .padding(.trailing, rightPad)
                .padding(.vertical, vPad)
                .frame(width: width, height: height, alignment: .leading)
            } else {
                Text("Nothing is playing.")
                    .foregroundColor(Velvet.Color.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            closeButtons
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    // The square cover for the sideways layout: rounded, glowing, same moving cover and touches.
    private func sidewaysCover(track: Track, tint: RGBColor?, side: CGFloat) -> some View {
        AltCoverFrame(albumKey: track.albumKey) {   // Batch 9a: alternate covers take turns
            CoverView(thumb: track.thumb, title: track.album, pixels: 600, corner: Velvet.Shape.cover,
                      motion: MotionAlbum(track: track))
        }
            .frame(width: side, height: side)
            .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
            .modifier(CoverBeatPulse(enabled: coverPulse, bpm: TraitsStore.shared.traits(for: track)?.bpm))
            .scaleEffect(player.isPlaying ? 1 : 0.94)
            .offset(x: coverShift)
            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.62), value: player.isPlaying)
            .accessibilityHidden(true)
            .overlay {
                CoverTouchLayer(track: track, accent: Velvet.Color.accent(tint), busy: $coverBusy,
                                feelBeat: $feelBeat, shift: $coverShift, open: { openFromCover($0, track: track) })
            }
    }

    // Something was picked on the cover (its menu, or a pinch).
    private func openFromCover(_ choice: CoverChoice, track: Track) {
        switch choice {
        case .fullSize: viewing = track
        case .songInfo: showSongInfo = true
        case .share: sharing = track
        }
    }

    // The window's safe-area insets (the screen is laid out edge to edge, so they are measured here).
    private static var safeInsets: UIEdgeInsets {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.keyWindow?.safeAreaInsets ?? .zero
    }

    // MARK: background

    @ViewBuilder
    private func background(track: Track?) -> some View {
        Group {
            if NowPlayingBackground.resolve(backgroundSetting) == .black {
                Color.black
            } else if Velvet.isFlat {
                // Flat look: plain colour, no blurred cover, no drift.
                Velvet.Color.groundTop
            } else {
                BlurredCoverBackground(track: track)
            }
        }
        .modifier(SwapHoldOnBackground(open: openSwap))
    }

    // MARK: art

    // The cover, full width from the top edge, melting into the background over its bottom 30%.
    // Paused, it shrinks a little; playing, it springs back.
    private func art(track: Track, tint: RGBColor?, width: CGFloat, height: CGFloat) -> some View {
        AltCoverFrame(albumKey: track.albumKey, corner: 0) {   // Batch 9a: alternate covers take turns
            CoverView(thumb: track.thumb, title: track.album, pixels: 600, corner: 0,
                      motion: MotionAlbum(track: track))
        }
            .frame(width: width, height: width)
            .modifier(CoverBeatPulse(enabled: coverPulse, bpm: TraitsStore.shared.traits(for: track)?.bpm, anchor: .top))
            .frame(width: width, height: height, alignment: .top)
            .clipped()
            .mask(
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: 0.7),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            )
            .scaleEffect(player.isPlaying ? 1 : 0.94, anchor: .top)
            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.62), value: player.isPlaying)
            .offset(x: coverShift)
            .accessibilityHidden(true)
            // The picture takes no touches: cropped on short phones, its hidden part would otherwise
            // still block the hold on the background (clipping does not clip touches).
            .allowsHitTesting(false)
            // Its own layer, so the menu and the gestures never touch the moving cover.
            // It stops where the song's title block starts.
            .overlay(alignment: .top) {
                CoverTouchLayer(track: track, accent: Velvet.Color.accent(tint), busy: $coverBusy,
                                feelBeat: $feelBeat, shift: $coverShift, open: { openFromCover($0, track: track) })
                    .frame(width: width, height: max(height - 28, 0))
            }
    }

    // MARK: title

    private func titleBlock(track: Track, accent: Color) -> some View {
        VStack(spacing: 5) {
            Text(track.album.uppercased())
                .font(Velvet.Font.caps)
                .foregroundColor(Velvet.Color.muted)
                .lineLimit(1)
            Text(track.title)
                .font(Velvet.Font.extraBold(26, relativeTo: .title2))
                .foregroundColor(Velvet.Color.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("nowPlayingTitle")
            Text(track.shownArtist)
                .font(Velvet.Font.bold(17, relativeTo: .headline))
                .foregroundColor(accent)
                .lineLimit(1)
            if showLyricLine {
                // Upright, the lyrics page covers this screen: nothing to light up behind it.
                LyricLineUnderTitle(track: track, covered: showLyrics && !layoutSideways)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: controls

    private var transport: some View {
        VelvetGlassGroup(spacing: 24) {
            HStack(spacing: 28) {
                Button(action: { skipTick += 1; player.previous() }) {
                    Image(systemName: "backward.fill")
                        .font(.title2)
                        .frame(width: 56, height: 56)
                        .modifier(VelvetGlassCircle())
                }
                .accessibilityLabel("Previous song")
                .accessibilityIdentifier("previousButton")
                Button(action: { player.togglePlayPause() }) {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 30))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: player.isPlaying)
                        .frame(width: 72, height: 72)
                        .modifier(VelvetGlassCircle())
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("playPauseButton")
                Button(action: { skipTick += 1; player.next() }) {
                    Image(systemName: "forward.fill")
                        .font(.title2)
                        .frame(width: 56, height: 56)
                        .modifier(VelvetGlassCircle())
                }
                .disabled(!player.queue.canGoNext)
                .accessibilityLabel("Next song")
                .accessibilityIdentifier("nextButton")
            }
            .buttonStyle(.plain)
            .foregroundColor(Velvet.Color.text)
        }
        .controlHaptic(trigger: player.isPlaying)
        .controlHaptic(trigger: skipTick)
    }

    // One row of small icons along the bottom.
    private func iconRow(accent: Color) -> some View {
        HStack(spacing: 0) {
            iconButton("quote.bubble", label: "Lyrics", id: "lyricsButton") { showLyrics = layoutSideways ? !showLyrics : true }
            iconButton("list.bullet", label: "Queue", id: "queueButton") { showQueue = true }
            // The system output picker; it turns the accent colour when the sound is not on the phone.
            AirPlayButton(active: UIColor(accent))
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
            iconButton("waveform.path.ecg", label: "Full-screen visualizer", id: "milkButton") { showMilk = true }
            iconButton("ellipsis", label: "More", id: "moreButton") { showMore = true }
        }
        .font(.title3)
    }

    private func iconButton(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundColor(Velvet.Color.muted)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // For VoiceOver (and the tests): a "Close" button that cannot be seen. Everyone else pulls the page down.
    private var closeButtons: some View {
        ZStack {
            Button(action: close) { Color.clear.frame(width: 120, height: 60).contentShape(Rectangle()) }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("nowPlayingClose")
        }
        // It lies over the cover, so a finger only reaches it when it is needed; otherwise a double
        // tap on that part of the cover would close the page.
        .allowsHitTesting(model.isFake || voiceOver || switchControl)
        // Clear content, not an almost-zero opacity: a nearly invisible view would ignore taps.
        .frame(width: 120, height: 60)
        // Kept clear of the status bar, where a tap would not reach it.
        .padding(.top, 120)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// Holding the background layer (and only that layer) for 0.5 s opens the quick-swap screen.
// Does nothing when no `open` is given, so the classic page is unchanged without it.
private struct SwapHoldOnBackground: ViewModifier {
    let open: (() -> Void)?

    func body(content: Content) -> some View {
        if let open = open {
            content
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 0.5) { open() }
                .accessibilityIdentifier("nowPlayingBackground")
        } else {
            content
        }
    }
}

// The page's sheets and covers, kept out of the main body so it stays readable.
struct NowPlayingSheets: ViewModifier {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var karaoke: KaraokeModel
    @EnvironmentObject private var stemMixer: StemMixerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @EnvironmentObject private var equalizer: EqualizerModel
    @EnvironmentObject private var automix: AutoMixModel
    @Binding var showQueue: Bool
    @Binding var showSongInfo: Bool
    @Binding var showKaraoke: Bool
    @Binding var showStemMixer: Bool
    @Binding var showMilk: Bool
    @Binding var showLyrics: Bool
    @Binding var showMore: Bool
    @Binding var afterMore: NowPlayingView.MoreChoice?
    @Binding var showBeatPads: Bool      // Batch 9e
    @Binding var showSingRecord: Bool    // Batch 9e

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showMore, onDismiss: openChoice) {
                NowPlayingMoreSheet(choose: { choice in
                    afterMore = choice
                    showMore = false
                }, close: { showMore = false })
                .environmentObject(player)
                .environmentObject(listening)
                .environmentObject(mixes)
                .environmentObject(karaoke)
                .environmentObject(stemMixer)
                .environmentObject(model)
                .environmentObject(automix)
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showSongInfo) {
                SongInfoSheet()
                    .environmentObject(player)
                    .environmentObject(songInfo)
                    .environmentObject(model)
            }
            .sheet(isPresented: $showKaraoke) {
                KaraokeSheet()
                    .environmentObject(player)
                    .environmentObject(karaoke)
                    .presentationDetents([.height(300), .medium])
            }
            .sheet(isPresented: $showStemMixer) {
                StemMixerSheet()
                    .environmentObject(stemMixer)
                    .presentationDetents([.large]) // the medium height cut off the last row
            }
            .sheet(isPresented: $showBeatPads) {      // Batch 9e
                BeatPadsSheet()
                    .environmentObject(player)
                    .environmentObject(karaoke)
                    .environmentObject(stemMixer)
                    .environmentObject(songInfo)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showSingRecord) {    // Batch 9e
                SingRecordSheet()
                    .environmentObject(player)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showQueue) {
                QueueView()
                    .environmentObject(player)
                    .environmentObject(listening)
            }
            .fullScreenCover(isPresented: $showMilk) {
                MilkView()
                    .environmentObject(player)
                    .environmentObject(model)
                    .environmentObject(equalizer)
            }
            .fullScreenCover(isPresented: $showLyrics) {
                LyricsView()
                    .environmentObject(player)
                    .environmentObject(listening)
                    .environmentObject(model)
            }
    }

    // Runs when the More sheet has finished closing: open what was picked in it.
    private func openChoice() {
        guard let choice = afterMore else { return }
        afterMore = nil
        switch choice {
        case .songInfo: showSongInfo = true
        case .karaoke: showKaraoke = true
        case .mixer: showStemMixer = true
        case .beatPads: showBeatPads = true
        case .singRecord: showSingRecord = true
        }
    }
}

// "More": everything that is not one of the basics. Like, shuffle, repeat, radio, song info,
// karaoke and the stem mixer, plus the small status pills (quality, shuffle, repeat, Mix).
private struct NowPlayingMoreSheet: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var mixes: MixesModel
    @EnvironmentObject private var karaoke: KaraokeModel
    @EnvironmentObject private var stemMixer: StemMixerModel
    @EnvironmentObject private var automix: AutoMixModel
    let choose: (NowPlayingView.MoreChoice) -> Void
    let close: () -> Void
    @State private var similarSeed: Track?
    @ObservedObject private var suggest = SuggestLessStore.shared
    @AppStorage(Batch9Keys.beatPads) private var beatPads = Batch9Keys.beatPadsDefault        // Batch 9e
    @AppStorage(Batch9Keys.singRecord) private var singRecord = Batch9Keys.singRecordDefault  // Batch 9e

    var body: some View {
        let track = player.currentTrack
        CoverTintReader(thumb: track?.thumb, title: track?.album ?? "") { tint in
            let accent = Velvet.Color.accent(tint)
            ScrollView {
                VStack(spacing: 18) {
                    StatePills()
                        .padding(.top, 24)
                    HStack(spacing: 0) {
                        if let track = track {
                            LikeButton(track: track, accent: accent)
                                .frame(maxWidth: .infinity)
                        }
                        Button(action: { player.toggleShuffle() }) {
                            Image(systemName: "shuffle")
                                .foregroundColor(player.queue.isShuffled ? accent : Velvet.Color.muted)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityLabel(player.queue.isShuffled ? "Shuffle on" : "Shuffle off")
                        .accessibilityIdentifier("shuffleButton")
                        Button(action: { player.cycleRepeat() }) {
                            Image(systemName: player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                                .foregroundColor(player.queue.repeatMode == .off ? Velvet.Color.muted : accent)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .accessibilityLabel("Repeat \(repeatWord)")
                        .accessibilityIdentifier("repeatButton")
                        if mixes.radioAvailable, let track = track {
                            Button(action: { Task { await mixes.startRadio(from: track, player: player) } }) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .foregroundColor(Velvet.Color.muted)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .accessibilityLabel("Start radio")
                            .accessibilityIdentifier("radioButton")
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.title2)
                    VStack(spacing: 8) {
                        SpeedMenu(id: "speedMenu") { speedRowLabel(accent: accent) }
                        row("info.circle", "Song info", id: "songInfoButton", on: false, accent: accent) { choose(.songInfo) }
                        row("music.mic", karaoke.mode == .normal ? "Karaoke" : "Karaoke on", id: "karaokeButton",
                            on: karaoke.mode != .normal, accent: accent) { choose(.karaoke) }
                        row("slider.vertical.3", stemMixer.levels.isFlat ? "Mixer" : "Mixer on", id: "stemMixerButton",
                            on: !stemMixer.levels.isFlat, accent: accent) { choose(.mixer) }
                        row("sparkles", "More like this", id: "moreLikeThisButton", on: false, accent: accent) {
                            similarSeed = track
                        }
                        if let track = track { suggestRows(track, accent: accent) }
                        row("bookmark", "Save moment", id: "saveMomentButton", on: false, accent: accent) {
                            MomentsModel.shared.saveNow(player: player)   // Batch 9d
                        }
                        if beatPads {   // Batch 9e
                            row("square.grid.2x2", "Beat pads", id: "beatPadsButton", on: false, accent: accent) { choose(.beatPads) }
                        }
                        if singRecord {   // Batch 9e
                            row("mic", "Sing and record", id: "singRecordButton", on: false, accent: accent) { choose(.singRecord) }
                        }
                        if automix.enabled { nextMixStyleRow(accent: accent) }
                    }
                    if let track = track {
                        AboutAlbumCard(track: track, accent: accent)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .velvetBackground(tint)
            .tint(accent)
        }
        .accessibilityIdentifier("nowPlayingMore")
        .undoBanner()
        .onAppear { UndoCenter.shared.moreOpen = true }
        .onDisappear { UndoCenter.shared.moreOpen = false }
        .sheet(item: $similarSeed) { SimilarView(seed: $0, onPlay: close) }
    }

    // "Suggest less" / "Never suggest", or "Suggest again" once set.
    @ViewBuilder
    private func suggestRows(_ track: Track, accent: Color) -> some View {
        let level = suggest.level(of: track)
        if level == nil {
            row("hand.thumbsdown", "Suggest less", id: "suggestLessButton", on: false, accent: accent) {
                suggest.choose(.less, for: track)
            }
        } else {
            row("arrow.uturn.backward", "Suggest again", id: "suggestAgainButton", on: true, accent: accent) {
                suggest.choose(nil, for: track)
            }
        }
        if level != .never {
            row("nosign", "Never suggest", id: "neverSuggestButton", on: false, accent: accent) {
                suggest.choose(.never, for: track)
            }
        }
    }

    private func row(_ symbol: String, _ title: String, id: String, on: Bool, accent: Color,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .frame(width: 28)
                    .foregroundColor(on ? accent : Velvet.Color.muted)
                Text(title)
                    .font(Velvet.Font.semibold(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundColor(Velvet.Color.faint)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .velvetCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    // The "Speed" row: looks like the other rows, opens the list of speeds.
    private func speedRowLabel(accent: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "speedometer")
                .frame(width: 28)
                .foregroundColor(player.speed == PlaybackSpeed.normal ? Velvet.Color.muted : accent)
            Text("Speed")
                .font(Velvet.Font.semibold(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.text)
            Spacer()
            Text(PlaybackSpeed.shortLabel(player.speed))
                .font(Velvet.Font.medium(14, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.muted)
            Image(systemName: "chevron.right")
                .font(.footnote)
                .foregroundColor(Velvet.Color.faint)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .velvetCard()
        .contentShape(Rectangle())
    }

    // "Next mix style": a style for the next blend only. Default = the style chosen in Settings.
    private func nextMixStyleRow(accent: Color) -> some View {
        let current = automix.nextMixStyle?.title ?? "Default"
        return Menu {
            Picker("Next mix style", selection: $automix.nextMixStyle) {
                Text("Default").tag(AutoMixStyle?.none)
                ForEach(AutoMixStyle.allCases) { style in
                    Text(style.title).tag(AutoMixStyle?.some(style))
                }
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "wand.and.stars")
                    .frame(width: 28)
                    .foregroundColor(automix.nextMixStyle == nil ? Velvet.Color.muted : accent)
                Text("Next mix style")
                    .font(Velvet.Font.semibold(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Text(current)
                    .font(Velvet.Font.medium(14, relativeTo: .body))
                    .foregroundColor(Velvet.Color.muted)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
                    .foregroundColor(Velvet.Color.faint)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .velvetCard()
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Next mix style, \(current)")
        .accessibilityIdentifier("nextMixStyleButton")
    }

    private var repeatWord: String {
        switch player.queue.repeatMode {
        case .off: return "off"
        case .all: return "all"
        case .one: return "one"
        }
    }
}

// MARK: background

// A soft, heavy blur of the cover's colours behind everything. It drifts very slowly, but only
// while this page is on screen, a song is playing and the screen is not still (Saver or Low Power Mode).
// When still it is just the plain ground colour: no blur, no drift (pure black with Saver).
// The drift is one SwiftUI animation (no timer, no polling).
private struct BlurredCoverBackground: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillLook) private var still
    let track: Track?
    @State private var drift = false

    private var shouldDrift: Bool {
        StillRule.mayAnimate(still: still, reduceMotion: reduceMotion, playing: player.isPlaying, sceneActive: scenePhase == .active)
    }

    var body: some View {
        ZStack {
            Color.black
            if StillRule.mayBlur(still: still) {
                if let track = track {
                    CoverView(thumb: track.thumb, title: track.album, pixels: 150, corner: 0)
                        .scaleEffect(drift ? 3.1 : 2.7)
                        .offset(x: drift ? 26 : -26, y: drift ? -18 : 18)
                        .blur(radius: 70)
                        .saturation(1.25)
                        .opacity(0.9)
                        .fxMarker(.blur)
                }
                // Keeps the text readable on bright covers.
                Color.black.opacity(0.32)
            } else {
                // Still: the plain ground colour (the Saver palette is pure black).
                Velvet.Color.groundTop
            }
        }
        .clipped()
        .fxMarker(.motion, active: shouldDrift)
        .onChange(of: shouldDrift, initial: true) { _, on in
            if on {
                withAnimation(.easeInOut(duration: 40).repeatForever(autoreverses: true)) { drift = true }
            } else {
                // A new, short animation replaces the endless one: the picture settles.
                withAnimation(.easeOut(duration: 1.5)) { drift = false }
            }
        }
    }
}

// MARK: lyric line

// The current line of timed lyrics, small, under the song title. Shows nothing when the song has
// no timed lyrics. Uses the lyrics page's own position checker (which pauses with the music).
// A line with word times lights up word by word, unless "Word highlight" is off.
private struct LyricLineUnderTitle: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stillLook) private var still
    @StateObject private var lyrics = LyricsModel()
    @State private var current: Int?
    @State private var offset = 0.0      // this song's lyric sync offset (set on the Lyrics page)
    @AppStorage(WordHighlight.key) private var wordModeRaw = WordHighlight.timed.rawValue
    let track: Track
    let covered: Bool

    private func readOffset() {
        let saved = LyricSync.clean(UserDefaults.standard.double(forKey: LyricSync.key(for: track.key)))
        if saved != offset { offset = saved }
    }

    var body: some View {
        Group {
            // Still (Saver or Low Power Mode): no live lyric line, its position checker would keep ticking.
            // The Lyrics page still works.
            if !still, case .ready(let lines, let synced) = lyrics.state, synced {
                ZStack {
                    LyricsTicker(times: lines.map { $0.time ?? 0 },
                                 paused: !player.isPlaying || scenePhase != .active, current: $current, offset: offset)
                        .fxMarker(.motion, active: player.isPlaying && scenePhase == .active)
                    line(lines)
                        .font(Velvet.Font.medium(14, relativeTo: .footnote))
                        .lineLimit(1)
                        .id(current)
                        .transition(.opacity)
                }
                .animation(.easeInOut(duration: 0.3), value: current)
                .frame(height: 20)
                .accessibilityIdentifier("nowPlayingLyricLine")
            } else {
                // Takes no room (it cancels the title block's spacing), but there must be something here:
                // with nothing inside, the loading task below would never run.
                Color.clear.frame(height: 0).padding(.top, -5)
            }
        }
        // The offset is changed on the Lyrics page; this picks it up when the saved value changes.
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in readOffset() }
        .task(id: track.key) {
            current = nil
            readOffset()
            await lyrics.load(track: track, server: model.server, provider: model.lyrics)
        }
    }

    // Only real word times are used here ("always" does not guess them): other lines stay plain.
    @ViewBuilder private func line(_ lines: [LyricLine]) -> some View {
        if let index = current, lines.indices.contains(index) {
            let mode: WordHighlight = WordHighlight.resolve(wordModeRaw) == .off ? .off : .timed
            if let words = mode.words(lines: lines, number: index) {
                // The hidden plain text holds the place, so the line sits exactly where a plain one does.
                Text(lines[index].text).hidden().overlay(alignment: .leading) {
                    WordLineText(words: words, lineEnd: WordHighlight.lineEnd(lines, index), offset: offset,
                                 paused: !player.isPlaying || scenePhase != .active || covered, fast: true,
                                 dimColor: Velvet.Color.muted)
                }
            } else {
                Text(lines[index].text).foregroundColor(Velvet.Color.muted)
            }
        } else {
            Text("")
        }
    }
}

// MARK: progress

// The progress bar, drawn as the song's shape: thin bars, loud and quiet, with the played part
// filled in. With no loudness numbers for the song it is a clean thin line. Drag to seek.
// It redraws twice a second, only while on screen and playing (paused, nothing ticks).
private struct SongShapeBar: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stillLook) private var still
    @Binding var scrubbing: Bool
    let accent: Color
    @State private var dragging = false
    @State private var dragValue = 0.0

    // Where the AutoMix blend starts, as 0...1 along the bar (nil = none lined up).
    private var mixFraction: Double? {
        MixPointMath.fraction(mixAt: player.plannedMixSeconds, duration: player.duration)
    }

    // "mix at 3:12" for VoiceOver, or nothing.
    private var mixSpoken: String {
        guard let at = player.plannedMixSeconds, mixFraction != nil else { return "" }
        return ", mix at \(Format.duration(ms: Int(at * 1000)))"
    }

    var body: some View {
        VStack(spacing: 4) {
            bar
            SpeedPill()
        }
    }

    private var bar: some View {
        let levels = shapeLevels()
        // Redraws only while playing with the app active, and at most once a second when still.
        let running = player.isPlaying && scenePhase == .active
        return TimelineView(.animation(minimumInterval: StillRule.progressInterval(still: still), paused: !running)) { _ in
            let total = max(player.duration, 1)
            let now = dragging ? dragValue : min(player.elapsed(), total)
            VStack(spacing: 6) {
                GeometryReader { geo in
                    Canvas { context, size in
                        draw(&context, size: size, levels: levels, fraction: now / total)
                        drawMixPoint(&context, size: size)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                scrubbing = true
                                dragging = true
                                dragValue = min(max(value.location.x / max(geo.size.width, 1), 0), 1) * total
                            }
                            .onEnded { value in
                                let target = min(max(value.location.x / max(geo.size.width, 1), 0), 1) * total
                                player.seek(to: target)
                                dragging = false
                                scrubbing = false
                            }
                    )
                }
                .frame(height: 36)
                HStack {
                    Text(Format.duration(ms: Int(now * 1000)))
                    Spacer()
                    Text("-" + Format.duration(ms: Int(max(total - now, 0) * 1000)))
                }
                .font(Velvet.Font.medium(12, relativeTo: .caption))
                .monospacedDigit()
                .foregroundColor(Velvet.Color.muted)
                .accessibilityHidden(true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song position")
            .accessibilityValue("\(Format.duration(ms: Int(now * 1000))) of \(Format.duration(ms: Int(total * 1000)))\(mixSpoken)")
            .accessibilityIdentifier("progressSlider")
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 10.0 : -10.0
                player.seek(to: min(max(player.elapsed() + step, 0), total))
            }
        }
        // Counts as motion for the probe only while it redraws faster than the allowed once a second.
        .fxMarker(.motion, active: running && !still)
    }

    // The loudness numbers for the song playing now (from the song map the Song info sheet loaded), or nil.
    private func shapeLevels() -> [Double]? {
        var map: SongMap?
        if case .ready(let found) = songInfo.status { map = found }
        let same = songInfo.loadedIdentity != nil && songInfo.loadedIdentity == player.currentSong?.identity
        return SongShape.levels(map: map, mapIsForThisSong: same, playerDuration: player.duration)
    }

    // A small tick where the AutoMix blend will start.
    private func drawMixPoint(_ context: inout GraphicsContext, size: CGSize) {
        guard let fraction = mixFraction else { return }
        let x = min(max(CGFloat(fraction) * size.width, 1.5), size.width - 1.5)
        let tick = CGRect(x: x - 1.5, y: 2, width: 3, height: size.height - 4)
        context.fill(Path(roundedRect: tick, cornerRadius: 1.5), with: .color(accent))
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, levels: [Double]?, fraction: Double) {
        let played = Velvet.Color.text
        let rest = Velvet.Color.text.opacity(0.28)
        if let levels = levels {
            let slot: CGFloat = 5
            let count = max(Int(size.width / slot), 1)
            let step = size.width / CGFloat(count)
            let bars = SongShape.bars(energy: levels, count: count)
            for (index, level) in bars.enumerated() {
                let barHeight = max(4, size.height * (0.18 + 0.82 * CGFloat(level)))
                let rect = CGRect(x: CGFloat(index) * step + step * 0.2, y: (size.height - barHeight) / 2,
                                  width: step * 0.6, height: barHeight)
                let isPlayed = (Double(index) + 0.5) / Double(count) <= fraction
                context.fill(Path(roundedRect: rect, cornerRadius: step * 0.3), with: .color(isPlayed ? played : rest))
            }
        } else {
            let line = CGRect(x: 0, y: size.height / 2 - 2, width: size.width, height: 4)
            context.fill(Path(roundedRect: line, cornerRadius: 2), with: .color(rest))
            let done = CGRect(x: 0, y: line.minY, width: size.width * CGFloat(min(max(fraction, 0), 1)), height: 4)
            context.fill(Path(roundedRect: done, cornerRadius: 2), with: .color(played))
            if dragging {
                let knob = CGRect(x: done.maxX - 7, y: size.height / 2 - 7, width: 14, height: 14)
                context.fill(Path(ellipseIn: knob), with: .color(played))
            }
        }
    }
}

// The list of speeds, as a menu with a check on the current one. Choosing stores it and tells the player.
struct SpeedMenu<Content: View>: View {
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(PlaybackSpeed.key) private var stored = PlaybackSpeed.normal
    let id: String
    @ViewBuilder let label: () -> Content

    var body: some View {
        let current = PlaybackSpeed.choices.contains(stored) ? stored : PlaybackSpeed.normal
        Menu {
            ForEach(PlaybackSpeed.choices, id: \.self) { speed in
                Button {
                    stored = speed
                    UserDefaults.standard.set(speed, forKey: PlaybackSpeed.key)
                    player.speedChanged()
                } label: {
                    if speed == current {
                        Label(PlaybackSpeed.label(speed), systemImage: "checkmark")
                    } else {
                        Text(PlaybackSpeed.label(speed))
                    }
                }
            }
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// A small pill by the progress bar while the speed is not normal; tapping it opens the speeds.
struct SpeedPill: View {
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(PlaybackSpeed.key) private var stored = PlaybackSpeed.normal   // redraws when the setting changes

    var body: some View {
        // The speed playing now (the host's while listening along).
        let current = player.followedSpeed ?? (PlaybackSpeed.choices.contains(stored) ? stored : PlaybackSpeed.normal)
        if current != PlaybackSpeed.normal {
            SpeedMenu(id: "speedPill") {
                Text(PlaybackSpeed.shortLabel(current))
                    .font(Velvet.Font.semibold(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Velvet.Color.text.opacity(0.18)))
            }
        }
    }
}

// Small pills: the quality that plays now, and shuffle / repeat when they are on.
struct StatePills: View {
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        HStack(spacing: 6) {
            VelvetTag(text: player.qualityLabel, icon: "waveform")
            if player.queue.isShuffled {
                VelvetTag(text: "Shuffle", icon: "shuffle", highlighted: true)
            }
            switch player.queue.repeatMode {
            case .off: EmptyView()
            case .all: VelvetTag(text: "Repeat all", icon: "repeat", highlighted: true)
            case .one: VelvetTag(text: "Repeat one", icon: "repeat.1", highlighted: true)
            }
            // A blend into the next song is lined up.
            if player.blendAhead || player.mixNowWaiting {
                VelvetTag(text: "Mix", icon: "wand.and.stars", highlighted: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("statePills")
    }
}

// iOS 27: lets the top bar shrink out of the way while scrolling. Older versions skip it.
struct MinimizingToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27, *) {
            content.toolbarMinimizationBehavior(.onScrollDown, for: .navigationBar)
        } else {
            content
        }
    }
}
