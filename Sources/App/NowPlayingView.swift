import SwiftUI

// The full player: glowing cover, title, progress bar, glass transport buttons, shuffle and repeat.
struct NowPlayingView: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var mixes: MixesModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var karaoke: KaraokeModel
    @EnvironmentObject private var stemMixer: StemMixerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @EnvironmentObject private var equalizer: EqualizerModel
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var showKaraoke = false
    @State private var showStemMixer = false
    @State private var showSongInfo = false
    @State private var showMilk = false
    @State private var skipTick = 0

    var body: some View {
        let track = player.currentTrack
        CoverTintReader(thumb: track?.thumb, title: track?.album ?? "") { tint in
            screen(track: track, tint: tint)
        }
    }

    private func screen(track: Track?, tint: RGBColor?) -> some View {
        let accent = Velvet.Color.accent(tint)
        return NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let track = track {
                        CoverView(thumb: track.thumb, title: track.album, pixels: 600, corner: Velvet.Shape.cover,
                                  motion: MotionAlbum(track: track))
                            .frame(maxWidth: 230)
                            // The glow: the cover's colour, 15% toward white.
                            .shadow(color: Velvet.Color.glowShadow(tint), radius: 13, x: 0, y: 12)
                            .padding(.top, 8)
                        VStack(spacing: 6) {
                            Text(track.album.uppercased())
                                .font(Velvet.Font.caps)
                                .foregroundColor(Velvet.Color.muted)
                                .lineLimit(1)
                            Text(track.title)
                                .font(Velvet.Font.nowPlayingTitle)
                                .foregroundColor(Velvet.Color.text)
                                .multilineTextAlignment(.center)
                                .accessibilityIdentifier("nowPlayingTitle")
                            Text(track.shownArtist)
                                .font(Velvet.Font.semibold(17, relativeTo: .headline))
                                .foregroundColor(accent)
                        }
                        StatePills()
                        ProgressBar()
                        controls(accent: accent)
                        if let message = player.errorMessage {
                            Text(message)
                                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                                .foregroundColor(.red)
                        }
                        UpNextSection(accent: accent, showQueue: { showQueue = true })
                    } else {
                        Text("Nothing is playing.")
                            .foregroundColor(Velvet.Color.muted)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            // A stronger, longer wash than the other pages: the whole screen carries the cover's colour.
            .velvetBackground(tint, glow: 0.5, reach: 0.65)
            .navigationTitle("Now Playing")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(MinimizingToolbar())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // Light text on purpose: the default purple-on-purple glass was hard to read.
                    Button(action: { dismiss() }) {
                        Text("Done")
                            .font(Velvet.Font.bold(16, relativeTo: .body))
                            .foregroundStyle(Velvet.Color.text)
                    }
                    .accessibilityIdentifier("nowPlayingDone")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: { showQueue = true }) {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(Velvet.Color.text)
                    }
                    .accessibilityLabel("Queue")
                    .accessibilityIdentifier("queueButton")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: { showSongInfo = true }) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Velvet.Color.text)
                    }
                    .accessibilityLabel("Song info")
                    .accessibilityIdentifier("songInfoButton")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: { showMilk = true }) {
                        Image(systemName: "waveform.path.ecg")
                            .foregroundStyle(Velvet.Color.text)
                    }
                    .accessibilityLabel("Full-screen visualizer")
                    .accessibilityIdentifier("milkButton")
                }
            }
            .sheet(isPresented: $showSongInfo) {
                SongInfoSheet()
                    .environmentObject(player)
                    .environmentObject(songInfo)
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
        .tint(accent)
    }

    private func controls(accent: Color) -> some View {
        VStack(spacing: 20) {
            VelvetGlassGroup(spacing: 24) {
                HStack(spacing: 24) {
                    Button(action: { skipTick += 1; player.previous() }) {
                        Image(systemName: "backward.fill")
                            .font(.title2)
                            .frame(width: 60, height: 60)
                            .modifier(VelvetGlassCircle())
                    }
                    .accessibilityLabel("Previous song")
                    .accessibilityIdentifier("previousButton")
                    Button(action: { player.togglePlayPause() }) {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30))
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: player.isPlaying)
                            .frame(width: 76, height: 76)
                            .modifier(VelvetGlassCircle())
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                    .accessibilityIdentifier("playPauseButton")
                    Button(action: { skipTick += 1; player.next() }) {
                        Image(systemName: "forward.fill")
                            .font(.title2)
                            .frame(width: 60, height: 60)
                            .modifier(VelvetGlassCircle())
                    }
                    .disabled(!player.queue.canGoNext)
                    .accessibilityLabel("Next song")
                    .accessibilityIdentifier("nextButton")
                }
                .buttonStyle(.plain)
                .foregroundColor(Velvet.Color.text)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: player.isPlaying)
            .sensoryFeedback(.impact(weight: .light), trigger: skipTick)

            HStack(spacing: 24) {
                Button(action: { player.toggleShuffle() }) {
                    Image(systemName: "shuffle")
                        .foregroundColor(player.queue.isShuffled ? accent : Velvet.Color.muted)
                }
                .accessibilityLabel(player.queue.isShuffled ? "Shuffle on" : "Shuffle off")
                .accessibilityIdentifier("shuffleButton")
                Button(action: { player.cycleRepeat() }) {
                    Image(systemName: player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundColor(player.queue.repeatMode == .off ? Velvet.Color.muted : accent)
                }
                .accessibilityLabel("Repeat \(repeatWord)")
                .accessibilityIdentifier("repeatButton")
                Button(action: { showLyrics = true }) {
                    Image(systemName: "quote.bubble")
                        .foregroundColor(Velvet.Color.muted)
                }
                .accessibilityLabel("Lyrics")
                .accessibilityIdentifier("lyricsButton")
                Button(action: { showKaraoke = true }) {
                    Image(systemName: "music.mic")
                        .foregroundColor(karaoke.mode == .normal ? Velvet.Color.muted : accent)
                }
                .accessibilityLabel(karaoke.mode == .normal ? "Karaoke" : "Karaoke on")
                .accessibilityIdentifier("karaokeButton")
                Button(action: { showStemMixer = true }) {
                    Image(systemName: "slider.vertical.3")
                        .foregroundColor(stemMixer.levels.isFlat ? Velvet.Color.muted : accent)
                }
                .accessibilityLabel(stemMixer.levels.isFlat ? "Mixer" : "Mixer on")
                .accessibilityIdentifier("stemMixerButton")
                if mixes.radioAvailable, let track = player.currentTrack {
                    Button(action: { Task { await mixes.startRadio(from: track, player: player) } }) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .foregroundColor(Velvet.Color.muted)
                    }
                    .accessibilityLabel("Start radio")
                    .accessibilityIdentifier("radioButton")
                }
                if let track = player.currentTrack {
                    LikeButton(track: track, accent: accent)
                }
            }
            .font(.title3)
        }
    }

    private var repeatWord: String {
        switch player.queue.repeatMode {
        case .off: return "off"
        case .all: return "all"
        case .one: return "one"
        }
    }
}

// The progress bar. It redraws twice a second, but only while it is on screen and the
// music is playing; paused or hidden, nothing ticks (saves battery).
private struct ProgressBar: View {
    @EnvironmentObject private var player: PlayerModel
    @State private var dragging = false
    @State private var dragValue = 0.0

    var body: some View {
        VStack(spacing: 2) {
            TimelineView(.animation(minimumInterval: 0.5, paused: !player.isPlaying)) { _ in
                let total = max(player.duration, 1)
                let now = dragging ? dragValue : min(player.elapsed(), total)
                VStack(spacing: 2) {
                    Slider(
                        value: Binding(get: { now }, set: { dragValue = $0 }),
                        in: 0...total,
                        onEditingChanged: { editing in
                            if editing {
                                dragging = true
                                dragValue = player.elapsed()
                            } else {
                                player.seek(to: dragValue)
                                dragging = false
                            }
                        }
                    )
                    .accessibilityIdentifier("progressSlider")
                    HStack {
                        Text(Format.duration(ms: Int(now * 1000)))
                        Spacer()
                        Text("-" + Format.duration(ms: Int(max(total - now, 0) * 1000)))
                    }
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .monospacedDigit()
                    .foregroundColor(Velvet.Color.muted)
                }
            }
        }
    }
}

// Small pills: the quality that plays now, and shuffle / repeat when they are on.
private struct StatePills: View {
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
            if player.blendAhead {
                VelvetTag(text: "Mix", icon: "wand.and.stars", highlighted: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("statePills")
    }
}

// The next few songs, with a link to the whole queue.
private struct UpNextSection: View {
    @EnvironmentObject private var player: PlayerModel
    let accent: Color
    let showQueue: () -> Void

    var body: some View {
        let next = Array(player.queue.upcoming.prefix(4))
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Up next")
                    .font(Velvet.Font.serif(22, relativeTo: .title3))
                    .foregroundColor(Velvet.Color.text)
                Spacer()
                Button(action: showQueue) {
                    Text("Full queue")
                        .font(Velvet.Font.bold(13, relativeTo: .footnote))
                        .foregroundColor(accent)
                }
                .accessibilityIdentifier("upNextAll")
            }
            .padding(.top, 8)
            if next.isEmpty {
                Text("Nothing queued after this song.")
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.muted)
            }
            VStack(spacing: 4) {
                ForEach(next) { item in
                    Button(action: { player.jump(toQueueID: item.id) }) {
                        HStack(spacing: 12) {
                            CoverView(thumb: item.track.thumb, title: item.track.album, pixels: 150, corner: 6,
                                      motion: MotionAlbum(track: item.track))
                                .frame(width: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.track.title)
                                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                    .foregroundColor(Velvet.Color.text)
                                    .lineLimit(1)
                                Text(item.track.shownArtist)
                                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                                    .foregroundColor(Velvet.Color.muted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(Format.duration(ms: item.track.durationMs))
                                .font(Velvet.Font.medium(12, relativeTo: .caption))
                                .monospacedDigit()
                                .foregroundColor(Velvet.Color.muted)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .velvetCard()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("upNextRow")
                }
            }
        }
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
