import SwiftUI
import WidgetKit

// Batch 8 (B2): the big home screen widget (systemLarge): cover, controls, the next 3 songs
// (WidgetSnapshot.upNext). Reads the same shared snapshot as the Now Playing widget.
struct BigHomeView: View {
    let snapshot: WidgetSnapshot
    let folder: URL?

    // Up next when the app filled it, else the recent songs.
    private var listTitle: String {
        (snapshot.upNext ?? []).isEmpty ? "RECENTLY PLAYED" : "UP NEXT"
    }

    private var listSongs: [WidgetSong] {
        if let next = snapshot.upNext, !next.isEmpty { return Array(next.prefix(WidgetSnapshot.upNextLimit)) }
        return Array(snapshot.recent.prefix(WidgetSnapshot.upNextLimit))
    }

    var body: some View {
        if let song = snapshot.current {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    WidgetCover(song: song, folder: folder, corner: 14)
                        .frame(width: 88, height: 88).fixedSize()
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(WidgetStyle.serif(22)).foregroundColor(WidgetStyle.text)
                            .lineLimit(2).minimumScaleFactor(0.85)
                        Text(song.artist)
                            .font(WidgetStyle.medium(14)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                controls(song: song)
                Rectangle().fill(WidgetStyle.muted.opacity(0.25)).frame(height: 1)
                    .accessibilityHidden(true)
                Text(listTitle).font(WidgetStyle.bold(10)).foregroundColor(WidgetStyle.muted)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(listSongs, id: \.id) { item in
                        HStack(spacing: 10) {
                            WidgetCover(song: item, folder: folder, corner: 6)
                                .frame(width: 32, height: 32).fixedSize()
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.title).font(WidgetStyle.bold(13)).foregroundColor(WidgetStyle.text).lineLimit(1)
                                Text(item.artist).font(WidgetStyle.medium(11)).foregroundColor(WidgetStyle.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(listTitle == "UP NEXT" ? "Up next" : "Recently played"): \(item.title) by \(item.artist)")
                    }
                    if listSongs.isEmpty {
                        Text("Songs you play show up here.")
                            .font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted)
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "waveform").foregroundColor(WidgetStyle.primary)
                Spacer()
                Text("Nothing played yet").font(WidgetStyle.serif(17)).foregroundColor(WidgetStyle.text)
                Text("Open Gufy to start").font(WidgetStyle.medium(12)).foregroundColor(WidgetStyle.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    // Previous, play or pause, next.
    private func controls(song: WidgetSong) -> some View {
        HStack {
            Spacer(minLength: 0)
            Button(intent: WidgetPreviousIntent()) {
                Image(systemName: "backward.fill").font(.system(size: 22)).frame(width: 48, height: 48)
            }
            .accessibilityLabel("Previous song")
            Spacer(minLength: 0)
            WidgetPlayButton(isPlaying: snapshot.isPlaying, size: 48, tint: song.tint)
                .accessibilityLabel(snapshot.isPlaying ? "Pause" : "Play")
            Spacer(minLength: 0)
            Button(intent: WidgetNextIntent()) {
                Image(systemName: "forward.fill").font(.system(size: 22)).frame(width: 48, height: 48)
            }
            .accessibilityLabel("Next song")
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
        .foregroundColor(WidgetStyle.text)
    }
}

struct GufyBigHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.bigHome, provider: NowPlayingProvider()) { entry in
            BigHomeView(snapshot: entry.snapshot, folder: entry.folder)
                .containerBackground(for: .widget) { WidgetBackground(tint: entry.snapshot.current?.tint) }
        }
        .configurationDisplayName("Gufy big player")
        .description("The song playing now, the controls and what plays next.")
        .supportedFamilies([.systemLarge])
    }
}
