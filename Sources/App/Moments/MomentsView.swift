import SwiftUI
import AVFoundation

// Batch 9d: the moments page: list, play the reel, share one as a video with the visualizer, delete.
// Opened from the Home shelf and with `-OpenPage moments:list`. Builder B3.
struct MomentsView: View {
    @ObservedObject private var store = MomentsModel.shared
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @StateObject private var reel = MomentReel()
    @StateObject private var maker = MomentShareMaker()

    var body: some View {
        List {
            if store.list.items.isEmpty {
                Text("No moments yet. Tap \"Save moment\" in Now Playing to keep the last 15 seconds.")
                    .foregroundColor(Velvet.Color.muted)
            } else {
                Section {
                    if reel.isPlaying {
                        Button { reel.stop() } label: { Label("Stop reel", systemImage: "stop.fill") }
                            .accessibilityIdentifier("momentsStopReel")
                    } else {
                        Button {
                            player.pause()
                            let files = store.list.items.compactMap { moment in
                                MomentPlayback.localFile(of: moment, model: model, player: player).map { (moment, $0) }
                            }
                            reel.play(files)
                        } label: { Label("Play reel", systemImage: "play.fill") }
                            .accessibilityIdentifier("momentsPlayReel")
                    }
                }
                if let message = maker.message {
                    Section { Text(message).accessibilityIdentifier("momentsMessage") }
                }
                Section {
                    ForEach(store.list.items) { moment in row(moment) }
                        .onDelete { offsets in
                            for at in offsets { store.delete(id: store.list.items[at].id) }
                        }
                }
                .accessibilityIdentifier("momentsList")
            }
        }
        .navigationTitle("Moments")
        .accessibilityIdentifier("momentsPage")
        .onDisappear { reel.stop() }
    }

    private func row(_ moment: Moment) -> some View {
        HStack(spacing: 12) {
            CoverView(thumb: MomentPlayback.thumb(of: moment, model: model), title: moment.album, pixels: 120)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(moment.title).font(Velvet.Font.semibold(16, relativeTo: .body)).lineLimit(1)
                Text("\(moment.artist) · \(MomentsModel.range(of: moment))")
                    .font(.footnote).foregroundColor(Velvet.Color.muted).lineLimit(1)
            }
            Spacer()
            if maker.workingId == moment.id {
                ProgressView(value: maker.progress).frame(width: 50)
                    .accessibilityLabel("Making video")
            } else if let file = maker.ready[moment.id] {
                ShareLink(item: file, preview: SharePreview(moment.title)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share video")
                .accessibilityIdentifier("momentShare")
            } else {
                Button {
                    maker.make(moment, model: model, player: player)
                } label: { Image(systemName: "film") }
                    .buttonStyle(.borderless)
                    .disabled(maker.workingId != nil)
                    .accessibilityLabel("Make a video to share")
                    .accessibilityIdentifier("momentShare")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { MomentPlayback.play(moment, model: model, player: player) }
    }
}

// Makes the share video of one moment at a time and remembers the finished files.
@MainActor
final class MomentShareMaker: ObservableObject {
    @Published var workingId: String?
    @Published var progress = 0.0
    @Published var message: String?
    @Published var ready: [String: URL] = [:]

    func make(_ moment: Moment, model: AppModel, player: PlayerModel) {
        guard workingId == nil else { return }
        message = nil
        guard let file = MomentPlayback.localFile(of: moment, model: model, player: player) else {
            message = "Download this song first to share its moment."
            return
        }
        workingId = moment.id
        progress = 0
        Task {
            let cover = await MomentsModel.coverImage(for: moment, model: model)
            do {
                let url = try await MomentVideoMaker.make(moment: moment, audio: file, cover: cover) { value in
                    Task { @MainActor in self.progress = value }
                }
                ready[moment.id] = url
            } catch {
                message = "The video could not be made."
            }
            workingId = nil
        }
    }
}

// Plays the saved moments one after the other on its own player (the main player is paused first).
@MainActor
final class MomentReel: ObservableObject {
    @Published private(set) var isPlaying = false
    private var player: AVQueuePlayer?
    private var endObserver: NSObjectProtocol?

    func play(_ clips: [(Moment, URL)]) {
        stop()
        guard !clips.isEmpty else { return }
        let items = clips.map { moment, file -> AVPlayerItem in
            let item = AVPlayerItem(url: file)
            item.forwardPlaybackEndTime = CMTime(seconds: moment.start + moment.length, preferredTimescale: 600)
            // Seek to the start before the item plays.
            item.seek(to: CMTime(seconds: moment.start, preferredTimescale: 600), completionHandler: nil)
            return item
        }
        let queue = AVQueuePlayer(items: items)
        player = queue
        isPlaying = true
        // The last item ending ends the reel.
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: items.last,
                                                             queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
        queue.play()
    }

    func stop() {
        player?.pause()
        player = nil
        if let observer = endObserver { NotificationCenter.default.removeObserver(observer) }
        endObserver = nil
        isPlaying = false
    }
}
