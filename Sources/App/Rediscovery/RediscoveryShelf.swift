import SwiftUI

// Batch 9d: Home's "Rediscover" card (one forgotten song a day, why, play, share card).
// Hidden when Batch9Keys.rediscovery is off or there is no pick.
struct RediscoveryShelf: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var listening: ListeningModel
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(Batch9Keys.rediscovery) private var enabled = Batch9Keys.rediscoveryDefault
    @AppStorage(Batch9Keys.rediscoveryPick) private var pickData = Data()
    @ObservedObject private var suggest = SuggestLessStore.shared

    @State private var track: Track?
    @State private var pick: RediscoveryPick?
    @State private var shareFile: URL?

    // UI tests: a fixed pick instead of the listening history.
    private static var isFake: Bool { ProcessInfo.processInfo.arguments.contains("-FakeRediscovery") }

    // Reruns the task when the library or the setting changes (and so after midnight, on the next Home visit).
    private var stamp: String { "\(enabled)-\(model.index.tracks.count)-\(suggest.version)-\(SuggestLess.day())" }

    var body: some View {
        VStack(spacing: 0) {   // not Group: an empty Group never runs its .task, so nothing would ever load
            if enabled, let track = track, let pick = pick {
                card(track: track, pick: pick)
            }
        }
        .task(id: stamp) { await load() }
    }

    private func card(track: Track, pick: RediscoveryPick) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VelvetSectionTitle("Rediscover").accessibilityAddTraits(.isHeader)
            HStack(spacing: 14) {
                CoverView(thumb: track.thumb, title: track.album)
                    .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(Velvet.Font.semibold(17, relativeTo: .headline))
                        .foregroundColor(Velvet.Color.text)
                        .lineLimit(2)
                    Text(track.shownArtist)
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(1)
                    Text(pick.reason)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                VStack(spacing: 10) {
                    Button { player.play(tracks: [track], from: 0) } label: {
                        Image(systemName: "play.fill")
                            .foregroundColor(Velvet.Color.ink)
                            .frame(width: 44, height: 44)
                            .background(Velvet.Color.primary, in: Circle())
                    }
                    .accessibilityLabel("Play \(track.title)")
                    .accessibilityIdentifier("rediscoveryPlay")
                    shareButton(track: track, pick: pick)
                }
            }
            .padding(14)
            .background(Velvet.Color.card, in: RoundedRectangle(cornerRadius: Velvet.Shape.card))
            .padding(.horizontal, 20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rediscoveryShelf")
        .task(id: track.key + pick.day) { await makeShareFile(track: track, pick: pick) }
    }

    @ViewBuilder
    private func shareButton(track: Track, pick: RediscoveryPick) -> some View {
        let icon = Image(systemName: "square.and.arrow.up")
            .foregroundColor(Velvet.Color.text)
            .frame(width: 44, height: 44)
            .background(Velvet.Color.cardRaised, in: Circle())
        if let file = shareFile {
            ShareLink(item: file, preview: SharePreview("Today's rediscovery")) { icon }
                .accessibilityLabel("Share \(track.title)")
                .accessibilityIdentifier("rediscoveryShare")
        } else {
            icon.opacity(0.4)
                .accessibilityLabel("Share \(track.title)")
                .accessibilityHint("Not ready yet")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("rediscoveryShare")
        }
    }

    // MARK: data

    private func load() async {
        guard enabled else { return }
        // Held-back songs are never the day's pick. Filtered off the main thread: the library is big.
        let held = suggest.list
        let all = model.index.tracks
        let tracks = await Task.detached(priority: .userInitiated) { held.allowed(all, day: SuggestLess.day()) }.value
        if Task.isCancelled { return }
        guard !tracks.isEmpty else {
            pick = nil
            track = nil
            return
        }
        let byKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let calendar = Calendar.current
        let now = Int(Date().timeIntervalSince1970)
        let day = Rediscovery.dayKey(Date(), calendar: calendar)

        if Self.isFake {
            let fixed = RediscoveryPick(day: day, trackKey: tracks[0].key, plays: 12, lastPlayed: 1_700_000_000,
                                        reason: Rediscovery.reason(plays: 12, lastPlayed: 1_700_000_000, calendar: calendar))
            pick = fixed
            track = tracks[0]
            return
        }

        // Today's pick is kept: reuse it while the day is the same and the song is still in the library.
        if let saved = try? JSONDecoder().decode(RediscoveryPick.self, from: pickData),
           saved.day == day, let found = byKey[saved.trackKey] {
            pick = saved
            track = found
            return
        }
        let usage = await listening.usageSnapshot()
        if Task.isCancelled { return }
        let fresh = Rediscovery.pick(usage: usage, playable: Set(byKey.keys), day: day, now: now, calendar: calendar)
        pickData = fresh.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        pick = fresh
        track = fresh.flatMap { byKey[$0.trackKey] }
    }

    private func makeShareFile(track: Track, pick: RediscoveryPick) async {
        shareFile = nil
        let cover = await CoverPicture.load(track: track, model: model)
        let tint = await CoverTint.tint(thumb: track.thumb, title: track.album, model: model)
        if Task.isCancelled { return }
        let card = RediscoveryShareCard(track: track, reason: pick.reason, cover: cover, tint: tint,
                                        size: ShareFormat.story.size)
        shareFile = await ShareCardImage.makeFile(card: card, format: .story,
                                                  name: ShareFileName.make(title: track.title, artist: track.shownArtist))
    }
}

// The share picture: "Today's rediscovery", cover, song and why.
struct RediscoveryShareCard: View {
    let track: Track
    let reason: String
    let cover: UIImage
    let tint: RGBColor?
    let size: CGSize

    var body: some View {
        let base = tint.map { Velvet.Color.from($0) } ?? Velvet.Color.primary
        let side = size.width * 0.7
        ZStack {
            LinearGradient(colors: [base.opacity(0.85), Velvet.Color.groundFoot], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 48) {
                Spacer(minLength: 0)
                Text("Today's rediscovery")
                    .font(Velvet.Font.semibold(44, relativeTo: .title))
                    .tracking(2)
                    .foregroundColor(Velvet.Color.text.opacity(0.8))
                Image(uiImage: cover)
                    .resizable().scaledToFill()
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.04))
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
                VStack(spacing: 14) {
                    Text(track.title)
                        .font(Velvet.Font.serif(72, relativeTo: .largeTitle))
                        .foregroundColor(Velvet.Color.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.5)
                    Text(track.shownArtist)
                        .font(Velvet.Font.medium(42, relativeTo: .title2))
                        .foregroundColor(Velvet.Color.muted)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                    Text(reason)
                        .font(Velvet.Font.medium(36, relativeTo: .title3))
                        .foregroundColor(Velvet.Color.text.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.top, 20)
                }
                .padding(.horizontal, 80)
                Spacer(minLength: 0)
                Text("Gufy")
                    .font(Velvet.Font.bold(30, relativeTo: .title3))
                    .tracking(6)
                    .foregroundColor(Velvet.Color.text.opacity(0.6))
                    .padding(.bottom, 90)
            }
            .padding(.top, 100)
        }
        .frame(width: size.width, height: size.height)
    }
}
