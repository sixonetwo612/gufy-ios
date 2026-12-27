import SwiftUI
import UIKit

// The Home shelf "Release radar" and when its rounds run (rules: Core/ReleaseRadar.swift).

@MainActor
final class ReleaseRadarModel: ObservableObject {
    static let shared = ReleaseRadarModel()
    static let quietSeconds: Double = 60     // nothing is asked this soon after launch

    @Published private(set) var cards: [RadarCard] = []
    private let started = Date()

    // Shows what is kept, then (well after launch) asks what is due. Cancelled when the app leaves the front.
    func run(app: AppModel, listening: ListeningModel) async {
        let today = CoverOfDay.day(Date())
        if app.isFake {
            cards = ProcessInfo.processInfo.arguments.contains("-FakeRadar") ? ReleaseRadarFake.cards(today: today) : []
            return
        }
        let usage = await listening.usageSnapshot()
        let tracks = app.index.tracks
        let albums = app.index.albums
        let likes = listening.likes
        let suggest = SuggestLessStore.shared.list
        let (artists, owned) = await Task.detached(priority: .utility) {
            (ReleaseRadar.watched(tracks: tracks, usage: usage, likes: likes, suggest: suggest),
             ReleaseRadar.owned(albums: albums))
        }.value
        let client = ReleaseRadarClient.shared
        cards = ReleaseRadar.cards(artists: artists, state: await client.current(), owned: owned, today: today)

        let wait = Self.quietSeconds - Date().timeIntervalSince(started)
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        if Task.isCancelled { return }
        await client.round(artists: artists)
        cards = ReleaseRadar.cards(artists: artists, state: await client.current(), owned: owned,
                                   today: CoverOfDay.day(Date()))
    }
}

// Put on the root view: runs only while the app is in front and the setting is on.
struct ReleaseRadarRounds: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ReleaseRadar.settingKey) private var enabled = ReleaseRadar.settingDefault

    func body(content: Content) -> some View {
        let active = scenePhase == .active
        content.task(id: "\(active)|\(enabled)|\(model.index.tracks.count)") {
            guard active, enabled, !model.index.tracks.isEmpty else { return }
            await ReleaseRadarModel.shared.run(app: model, listening: listening)
        }
    }
}

struct ReleaseRadarShelf: View {
    @ObservedObject private var radar = ReleaseRadarModel.shared
    @AppStorage(ReleaseRadar.settingKey) private var enabled = ReleaseRadar.settingDefault
    // Cards grow with the text size, up to a width that still fits the screen.
    @ScaledMetric(relativeTo: .subheadline) private var scaledWidth: CGFloat = 150

    var body: some View {
        if enabled && !radar.cards.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                VelvetSectionTitle("Release radar").accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(radar.cards) { card in
                            ReleaseCard(card: card, width: min(scaledWidth, 280))
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("shelfReleaseRadar")
        }
    }
}

// One release. Tapping searches Apple Music's website for it.
private struct ReleaseCard: View {
    let card: RadarCard
    let width: CGFloat
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var image: UIImage?

    var body: some View {
        Button {
            if let url = ReleaseRadar.appleMusicURL(artist: card.artist, title: card.title) { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                // The usual lettered tile until (or unless) there is a cover.
                CoverView(thumb: nil, title: card.title)
                    .overlay {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        }
                    }
                    .frame(width: width, height: width)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                // The shelf is as tall as its first card, so every card keeps the same height.
                Text(card.title)
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.text)
                    .lineLimit(2, reservesSpace: true)
                Text(card.artist)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .lineLimit(1)
                Text(card.when)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .lineLimit(1)
            }
            .multilineTextAlignment(.leading)
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(card.title), \(card.artist), \(card.when), searches Apple Music")
        .accessibilityIdentifier("releaseCard.\(card.title)")
        .task(id: card.id) {
            guard !model.isFake, let data = await ReleaseRadarClient.shared.coverData(card.id) else { return }
            image = await Task.detached(priority: .utility) {
                LockScreenStill.downsample(data, maxPixel: 500)
            }.value
        }
    }
}
