import SwiftUI

// Batch 9d: Home's "Moments" shelf (newest moments, opens MomentsView). Hidden when
// Batch9Keys.moments is off or there are none. Builder B3.
struct MomentsShelf: View {
    @AppStorage(Batch9Keys.moments) private var enabled = Batch9Keys.momentsDefault
    @ObservedObject private var store = MomentsModel.shared
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var router: AppRouter

    private var newest: [Moment] { Array(store.list.items.prefix(10)) }

    var body: some View {
        if enabled && !store.list.items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VelvetSectionTitle("Moments").accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("See all") { router.pending = .moments }
                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                        .padding(.trailing, 20)
                        .accessibilityIdentifier("momentsSeeAll")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(newest) { moment in
                            Button { MomentPlayback.play(moment, model: model, player: player) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    CoverView(thumb: MomentPlayback.thumb(of: moment, model: model), title: moment.album)
                                    Text(moment.title)
                                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                        .foregroundColor(Velvet.Color.text)
                                        .lineLimit(1)
                                    Text(MomentsModel.range(of: moment))
                                        .font(Velvet.Font.semibold(13, relativeTo: .caption))
                                        .foregroundColor(Velvet.Color.muted)
                                }
                                .frame(width: 140, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(moment.title), \(MomentsModel.range(of: moment))")
                            .accessibilityHint("Plays the moment")
                            .accessibilityAddTraits(.isButton)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("momentsShelf")
        }
    }
}

// What the shelf and the page share: finding a moment's song and playing it from the moment's start.
@MainActor
enum MomentPlayback {
    static func track(of moment: Moment, model: AppModel) -> Track? {
        model.index.tracks.first { $0.key == moment.trackKey }
    }

    static func thumb(of moment: Moment, model: AppModel) -> String? {
        model.index.albums.first(where: { $0.id == moment.albumKey })?.thumb ?? track(of: moment, model: model)?.thumb
    }

    // Plays the song, jumping to where the moment starts.
    static func play(_ moment: Moment, model: AppModel, player: PlayerModel) {
        guard let song = track(of: moment, model: model) else { return }
        player.play(tracks: [song], from: 0)
        player.seek(to: moment.start)
    }

    // The song's file on this phone: downloaded first, then the cached one. Nil = not here.
    static func localFile(of moment: Moment, model: AppModel, player: PlayerModel) -> URL? {
        if let saved = player.downloads?.store.file(forTrack: moment.trackKey) { return saved }
        guard let song = track(of: moment, model: model) else { return nil }
        return player.readyFile(for: song)
    }
}
