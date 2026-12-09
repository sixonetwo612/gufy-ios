import SwiftUI
import UIKit
import AppIntents

// The look of the widgets and the Live Activity, in the Velvet style: plum ground, the cover's
// colour washing the top, a serif title and Manrope. The views live here (compiled into the app
// AND the extension) so the app can draw them on a preview page for screenshots.

enum WidgetStyle {
    static let groundTop = Color(red: 0x1A / 255, green: 0x14 / 255, blue: 0x20 / 255)
    static let groundFoot = Color(red: 0x0E / 255, green: 0x0B / 255, blue: 0x12 / 255)
    static let text = Color(red: 0xF4 / 255, green: 0xF1 / 255, blue: 0xF8 / 255)
    static let muted = Color(red: 0xB2 / 255, green: 0xAC / 255, blue: 0xBD / 255)
    static let primary = Color(red: 1, green: 0x52 / 255, blue: 0x66 / 255)

    // Fonts fall back to the system's own if the extension could not load the bundled ones.
    static func serif(_ size: CGFloat) -> Font { .custom("Newsreader16pt-Medium", size: size) }
    static func bold(_ size: CGFloat) -> Font { .custom("Manrope-Bold", size: size) }
    static func medium(_ size: CGFloat) -> Font { .custom("Manrope-Medium", size: size) }

    static func color(_ tint: WidgetTint?) -> Color {
        guard let tint = tint else { return primary }
        return Color(red: tint.r, green: tint.g, blue: tint.b)
    }

    // The tint lightened a little so it stays readable on the dark ground.
    static func accent(_ tint: WidgetTint?) -> Color {
        guard let tint = tint else { return primary }
        return Color(red: tint.r + (1 - tint.r) * 0.25, green: tint.g + (1 - tint.g) * 0.25,
                     blue: tint.b + (1 - tint.b) * 0.25)
    }
}

// The plum background with the cover colour at the top.
struct WidgetBackground: View {
    var tint: WidgetTint?

    var body: some View {
        ZStack {
            LinearGradient(colors: [WidgetStyle.groundTop, WidgetStyle.groundFoot], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [WidgetStyle.color(tint).opacity(0.5), .clear], startPoint: .top, endPoint: .center)
        }
    }
}

// A cover from the shared folder, or a coloured tile with the first letter.
struct WidgetCover: View {
    let song: WidgetSong?
    let folder: URL?
    var corner: CGFloat = 10

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = loadImage() {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    placeholder
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private func loadImage() -> UIImage? {
        guard let name = song?.coverFile, let folder = folder else { return nil }
        let path = folder.appendingPathComponent((name as NSString).lastPathComponent).path
        return UIImage(contentsOfFile: path)
    }

    private var placeholder: some View {
        let base = WidgetStyle.color(song?.tint)
        let letter = song?.title.first.map { String($0).uppercased() } ?? "♪"
        return LinearGradient(colors: [base, base.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                GeometryReader { geometry in
                    Text(letter)
                        .font(.system(size: geometry.size.width * 0.42, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
    }
}

// Draws a play/pause icon for an intent Toggle. iOS flips the icon the moment it is tapped
// (it does not wait for the app), which is what makes the buttons feel fast.
struct PlayPauseToggleStyle: ToggleStyle {
    var iconSize: CGFloat
    var circle: CGFloat? = nil          // a round coloured button of this size, or none
    var tint: WidgetTint? = nil

    func makeBody(configuration: Configuration) -> some View {
        let icon = Image(systemName: configuration.isOn ? "pause.fill" : "play.fill")
            .font(.system(size: iconSize, weight: circle == nil ? .regular : .bold))
        if let circle = circle {
            icon.foregroundColor(WidgetStyle.groundFoot)
                .frame(width: circle, height: circle)
                .background(Circle().fill(WidgetStyle.accent(tint)))
        } else {
            icon
        }
    }
}

// The round play/pause button (an App Intent, so it works without opening the app).
struct WidgetPlayButton: View {
    let isPlaying: Bool
    var size: CGFloat = 36
    var tint: WidgetTint?

    var body: some View {
        Toggle(isOn: isPlaying, intent: SetPlayingIntent()) { EmptyView() }
            .toggleStyle(PlayPauseToggleStyle(iconSize: size * 0.42, circle: size, tint: tint))
            .buttonStyle(.plain)
    }
}

private struct NothingYet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "waveform").foregroundColor(WidgetStyle.primary)
            Spacer()
            Text("Nothing played yet").font(WidgetStyle.serif(17)).foregroundColor(WidgetStyle.text)
            Text("Open Gufy to start").font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// Home screen, small.
struct NowPlayingSmallView: View {
    let snapshot: WidgetSnapshot
    let folder: URL?

    var body: some View {
        if let song = snapshot.current {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    WidgetCover(song: song, folder: folder, corner: 9).frame(width: 54)
                    Spacer(minLength: 0)
                    WidgetPlayButton(isPlaying: snapshot.isPlaying, size: 38, tint: song.tint)
                }
                Spacer(minLength: 6)
                Text(song.title)
                    .font(WidgetStyle.serif(17)).foregroundColor(WidgetStyle.text)
                    .lineLimit(2).minimumScaleFactor(0.85)
                Text(song.artist)
                    .font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted).lineLimit(1)
            }
        } else {
            NothingYet()
        }
    }
}

// StandBy (the phone on its side while charging): big cover, title, artist and play,
// readable from across a room. No background of its own: StandBy draws black (or red at night).
struct NowPlayingStandByView: View {
    let snapshot: WidgetSnapshot
    let folder: URL?

    var body: some View {
        if let song = snapshot.current {
            // StandBy's space is square: cover and play on top, the title gets the full width.
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 0) {
                    WidgetCover(song: song, folder: folder, corner: 12).frame(width: 72)
                    Spacer(minLength: 6)
                    WidgetPlayButton(isPlaying: snapshot.isPlaying, size: 46, tint: song.tint)
                        .widgetAccentable()
                }
                Spacer(minLength: 4)
                Text(song.title)
                    .font(WidgetStyle.serif(22)).foregroundColor(WidgetStyle.text)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(song.artist)
                    .font(WidgetStyle.medium(14)).foregroundColor(WidgetStyle.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            NothingYet()
        }
    }
}

// Home screen, medium: the song on the left, the last few on the right.
struct NowPlayingMediumView: View {
    let snapshot: WidgetSnapshot
    let folder: URL?

    var body: some View {
        if let song = snapshot.current {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        WidgetCover(song: song, folder: folder, corner: 10).frame(width: 64)
                        Spacer(minLength: 0)
                        WidgetPlayButton(isPlaying: snapshot.isPlaying, size: 38, tint: song.tint)
                    }
                    Spacer(minLength: 6)
                    Text(song.title)
                        .font(WidgetStyle.serif(18)).foregroundColor(WidgetStyle.text)
                        .lineLimit(2).minimumScaleFactor(0.85)
                    Text(song.artist)
                        .font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 7) {
                    Text("RECENTLY PLAYED")
                        .font(WidgetStyle.bold(10)).foregroundColor(WidgetStyle.muted)
                    ForEach(Array(snapshot.recent.prefix(2)), id: \.id) { item in
                        HStack(spacing: 8) {
                            WidgetCover(song: item, folder: folder, corner: 5).frame(width: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.title).font(WidgetStyle.bold(12)).foregroundColor(WidgetStyle.text).lineLimit(1)
                                Text(item.artist).font(WidgetStyle.medium(10)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                            }
                        }
                    }
                    if snapshot.recent.isEmpty {
                        Text("Songs you play show up here.")
                            .font(WidgetStyle.medium(11)).foregroundColor(WidgetStyle.muted)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            NothingYet()
        }
    }
}

// Home screen, large: the playing song with its buttons (back, play, next, heart), then the
// songs played before it and two quick buttons (the first mix, shuffle). All buttons are App
// Intents, so they work without opening the app.
struct NowPlayingLargeView: View {
    let snapshot: WidgetSnapshot
    let folder: URL?

    var body: some View {
        if let song = snapshot.current {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    WidgetCover(song: song, folder: folder, corner: 12)
                        .frame(width: 64, height: 64).fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(WidgetStyle.serif(21)).foregroundColor(WidgetStyle.text)
                            .lineLimit(1).minimumScaleFactor(0.85)
                        Text(song.artist)
                            .font(WidgetStyle.medium(13)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                controls(song: song)
                Rectangle().fill(WidgetStyle.muted.opacity(0.25)).frame(height: 1)
                Text("RECENTLY PLAYED")
                    .font(WidgetStyle.bold(10)).foregroundColor(WidgetStyle.muted)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(snapshot.recent.prefix(2)), id: \.id) { item in
                        HStack(spacing: 10) {
                            WidgetCover(song: item, folder: folder, corner: 6)
                                .frame(width: 32, height: 32).fixedSize()
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.title).font(WidgetStyle.bold(13)).foregroundColor(WidgetStyle.text).lineLimit(1)
                                Text(item.artist).font(WidgetStyle.medium(11)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    if snapshot.recent.isEmpty {
                        Text("Songs you play show up here.")
                            .font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted)
                    }
                }
                Spacer(minLength: 0)
                quickButtons
            }
        } else {
            NothingYet()
        }
    }

    // Back, play or pause, next, and the heart.
    private func controls(song: WidgetSong) -> some View {
        HStack {
            Button(intent: WidgetPreviousIntent()) {
                Image(systemName: "backward.fill").font(.system(size: 20)).frame(width: 44, height: 44)
            }
            Spacer(minLength: 0)
            WidgetPlayButton(isPlaying: snapshot.isPlaying, size: 44, tint: song.tint)
            Spacer(minLength: 0)
            Button(intent: WidgetNextIntent()) {
                Image(systemName: "forward.fill").font(.system(size: 20)).frame(width: 44, height: 44)
            }
            Spacer(minLength: 0)
            Toggle(isOn: snapshot.isLiked ?? false, intent: SetLikedIntent()) { EmptyView() }
                .toggleStyle(LikeToggleStyle(tint: song.tint))
        }
        .buttonStyle(.plain)
        .foregroundColor(WidgetStyle.text)
    }

    // "Play <first mix>" and "Shuffle".
    private var quickButtons: some View {
        HStack(spacing: 8) {
            if let mix = snapshot.topMixName {
                Button(intent: PlayTopMixIntent()) { pill("sparkles", mix) }
            }
            Button(intent: WidgetShuffleIntent()) { pill("shuffle", "Shuffle") }
        }
        .buttonStyle(.plain)
    }

    private func pill(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold))
            Text(text).font(WidgetStyle.bold(12)).lineLimit(1)
        }
        .foregroundColor(WidgetStyle.text)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(Color.white.opacity(0.12)))
    }
}

// Lock screen, the rectangle: song plus artist.
struct LockRectangularView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: snapshot.isPlaying ? "waveform" : "pause.fill")
                .font(.title3)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(snapshot.current?.title ?? "Gufy").font(.headline).lineLimit(1)
                Text(snapshot.current?.artist ?? "Nothing played yet").font(.caption).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

// Lock screen, the circle: a button that plays the first mix.
struct LockCircularView: View {
    var body: some View {
        Button(intent: PlayTopMixIntent()) {
            Image(systemName: "sparkles").font(.title2).widgetAccentable()
        }
        .buttonStyle(.plain)
    }
}

// MARK: Live Activity

// The progress line: drawn by the system from the dates while playing (no updates needed).
struct ActivityProgress: View {
    let state: GufyActivityAttributes.ContentState

    var body: some View {
        Group {
            if state.isPlaying && state.duration > 0 {
                ProgressView(timerInterval: state.start...state.end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: min(state.elapsed, max(state.duration, 1)), total: max(state.duration, 1))
            }
        }
        .progressViewStyle(.linear)
        .tint(WidgetStyle.accent(state.tint))
    }
}

// "Mix in 0:12": the system counts down to the AutoMix blend (the app is not woken for it).
// Shows nothing when no blend is lined up, the music is paused or the moment has passed.
struct MixInLabel: View {
    let state: GufyActivityAttributes.ContentState

    var body: some View {
        if state.isPlaying, let at = state.mixAt, at > Date() {
            HStack(spacing: 4) {
                Image(systemName: "wand.and.stars").font(.system(size: 11))
                Text("Mix in").font(WidgetStyle.medium(12))
                Text(timerInterval: Date()...at, countsDown: true, showsHours: false)
                    .font(WidgetStyle.medium(12))
                    .monospacedDigit()
                    .frame(width: 38, alignment: .leading)
            }
            .foregroundColor(WidgetStyle.accent(state.tint))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// Batch 8: "moon 12:30": the system counts down to the sleep timer's stop. Shows nothing without
// a stop time or once it has passed. Sits next to the mix countdown when both are there.
struct SleepInLabel: View {
    let state: GufyActivityAttributes.ContentState

    // "12 minutes left" (rounded up), or "less than a minute left", so VoiceOver does not read raw digits.
    static func spoken(minutesLeft seconds: TimeInterval) -> String {
        let minutes = Int((max(seconds, 0) / 60).rounded(.up))
        if minutes <= 1 { return "less than a minute left" }
        return "\(minutes) minutes left"
    }

    var body: some View {
        if let end = state.sleepEnd, end > Date() {
            HStack(spacing: 4) {
                Image(systemName: "moon.fill").font(.system(size: 11))
                Text(timerInterval: Date()...end, countsDown: true, showsHours: true)
                    .font(WidgetStyle.medium(12))
                    .monospacedDigit()
            }
            .foregroundColor(WidgetStyle.accent(state.tint))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Sleep timer")
            .accessibilityValue(Self.spoken(minutesLeft: end.timeIntervalSinceNow))
        }
    }
}

// The mix countdown and the sleep countdown on one row. Nothing at all when neither is there.
struct ActivityCountdowns: View {
    let state: GufyActivityAttributes.ContentState

    var body: some View {
        let showsMix = state.isPlaying && (state.mixAt.map { $0 > Date() } ?? false)
        let showsSleep = state.sleepEnd.map { $0 > Date() } ?? false
        if showsMix || showsSleep {
            HStack(spacing: 12) {
                MixInLabel(state: state)
                SleepInLabel(state: state)
                if !showsMix { Spacer(minLength: 0) }
            }
        }
    }
}

// Batch 8: "Next: Title - Artist" on one line (big island only).
struct UpNextLine: View {
    let state: GufyActivityAttributes.ContentState

    var body: some View {
        if let title = state.nextTitle, !title.isEmpty {
            let artist = state.nextArtist ?? ""
            Text(artist.isEmpty ? "Next: \(title)" : "Next: \(title) - \(artist)")
                .font(WidgetStyle.medium(12))
                .foregroundColor(WidgetStyle.muted)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(artist.isEmpty ? "Up next: \(title)" : "Up next: \(title) by \(artist)")
        }
    }
}

// Batch 8: the current lyric line, one line, cut off with "..." when long.
struct LyricLineLabel: View {
    let line: String
    var size: CGFloat = 13

    var body: some View {
        Text(line)
            .font(WidgetStyle.medium(size))
            .foregroundColor(WidgetStyle.muted)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Lyric: \(line)")
    }
}

// The heart: iOS flips it the moment it is tapped, like the play button.
struct LikeToggleStyle: ToggleStyle {
    var tint: WidgetTint?

    func makeBody(configuration: Configuration) -> some View {
        Image(systemName: configuration.isOn ? "heart.fill" : "heart")
            .font(.system(size: 20))
            .foregroundColor(configuration.isOn ? WidgetStyle.accent(tint) : WidgetStyle.muted)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

// Previous, play/pause, next stay in the middle; the heart sits at the right edge.
struct ActivityButtons: View {
    let state: GufyActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 28) {
            Button(intent: WidgetPreviousIntent()) {
                Image(systemName: "backward.fill").font(.system(size: 20))
            }
            Toggle(isOn: state.isPlaying, intent: SetPlayingIntent()) { EmptyView() }
                .toggleStyle(PlayPauseToggleStyle(iconSize: 26))
            Button(intent: WidgetNextIntent()) {
                Image(systemName: "forward.fill").font(.system(size: 20))
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) {
            Toggle(isOn: state.liked ?? false, intent: SetLikedIntent()) { EmptyView() }
                .toggleStyle(LikeToggleStyle(tint: state.tint))
                .accessibilityLabel((state.liked ?? false) ? "Unlike" : "Like")
        }
        .buttonStyle(.plain)
        .foregroundColor(WidgetStyle.text)
    }
}

// The lock screen banner, and the same thing in the expanded Dynamic Island.
struct LiveActivityBannerView: View {
    let state: GufyActivityAttributes.ContentState
    let folder: URL?

    var body: some View {
        let song = WidgetSong(id: "", title: state.title, artist: state.artist, album: "",
                              coverFile: state.coverFile, tint: state.tint)
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                WidgetCover(song: song, folder: folder, corner: 10).frame(width: 56)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.title).font(WidgetStyle.serif(19)).foregroundColor(WidgetStyle.text).lineLimit(1)
                    Text(state.artist).font(WidgetStyle.medium(13)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                    if state.lyricOnLock == true, state.isPlaying, let line = state.lyricLine, !line.isEmpty {
                        LyricLineLabel(line: line, size: 12).padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }
            MixInLabel(state: state)
            ActivityProgress(state: state)
            ActivityButtons(state: state)
        }
        .padding(16)
    }
}
