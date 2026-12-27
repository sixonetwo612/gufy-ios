import SwiftUI

// Song info, "Samples and credits": asked only when the row is tapped (MusicBrainz is slow), except that a
// kept answer shows at once. Leaving the sheet or changing song cancels. Rules in Core/SongLinks.swift.

@MainActor
final class SongLinksModel: ObservableObject {
    enum State {
        case idle
        case looking(String)
        case done(SongLinksResult)
    }

    // The demo (-FakePlex) never touches the network or the disk; -FakeSamples gives made-up links.
    private static let isDemo = ProcessInfo.processInfo.arguments.contains("-FakePlex")
    private static let fakeSamples = ProcessInfo.processInfo.arguments.contains("-FakeSamples")

    @Published private(set) var state: State = .idle
    @Published private(set) var library: [String: Track] = [:]   // linked id to the library's song

    // `ask` false: only what is already kept.
    func load(title: String, artist: String, tracks: [Track], ask: Bool) async {
        let result: SongLinksResult
        if Self.isDemo {
            guard ask else { return }
            result = Self.fakeSamples ? .found(SongLinksFake.links(), partial: false) : .offline
        } else if ask {
            state = .looking("Asking MusicBrainz…")
            result = await SongLinksClient.shared.lookUp(title: title, artist: artist) { [weak self] line in
                await self?.say(line)
            }
        } else {
            guard let kept = await SongLinksClient.shared.cached(title: title, artist: artist) else { return }
            result = .found(kept, partial: false)
        }
        if Task.isCancelled || result == .cancelled {
            state = .idle
            return
        }
        if case .found(let links, _) = result {
            let linked = links.linked
            library = await Task.detached(priority: .userInitiated) {
                SongLinkRules.inLibrary(linked, tracks: tracks)
            }.value
        }
        state = .done(result)
    }

    private func say(_ line: String) {
        state = .looking(line)
    }
}

struct SongLinksSection: View {
    let track: Track

    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL
    @Environment(\.stillLook) private var still
    @StateObject private var model = SongLinksModel()
    @State private var asked = 0                        // how often the user asked
    @State private var expanded: Set<String> = []       // groups showing everything

    var body: some View {
        VStack(spacing: 12) {
            switch model.state {
            case .idle:
                askButton("Samples and credits", id: "songLinksAsk")
            case .looking(let line):
                if !still { ProgressView().tint(Velvet.Color.text) }
                note(line, id: "songLinksProgress")
                note("This can take a while. Closing this page stops it.", id: "songLinksWait")
            case .done(let result):
                answer(result)
            }
            note("The song's title and artist are sent to MusicBrainz, the open music encyclopedia.",
                 id: "songLinksSent")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .task(id: asked) {
            await model.load(title: track.title, artist: track.shownArtist, tracks: app.index.tracks,
                             ask: asked > 0)
        }
    }

    @ViewBuilder
    private func answer(_ result: SongLinksResult) -> some View {
        switch result {
        case .found(let links, let partial):
            if links.isEmpty {
                note(links.recording == nil
                     ? "MusicBrainz doesn't know this song by that title and artist."
                     : "MusicBrainz lists no samples, covers or credits for this song yet.",
                     id: "songLinksStatus")
            }
            group("Samples", links.samples)
            group("Sampled by", links.sampledBy)
            group("Cover of", links.coverOf)
            group("Covered by", links.coveredBy)
            credits(links.credits)
            if partial {
                note("Some of it could not be fetched, so this may be incomplete.", id: "songLinksStatus")
                askButton("Try again", id: "songLinksRetry")
            }
        case .busy:
            failure("MusicBrainz is busy. Try again in a few minutes.")
        case .offline:
            failure("You're offline. Samples and credits need Wi-Fi.")
        case .failed:
            failure("MusicBrainz couldn't answer. Try again later.")
        case .cancelled:
            askButton("Samples and credits", id: "songLinksAsk")
        }
    }

    @ViewBuilder
    private func failure(_ text: String) -> some View {
        note(text, id: "songLinksStatus")
        askButton("Try again", id: "songLinksRetry")
    }

    private func note(_ text: String, id: String) -> some View {
        Text(text)
            .font(Velvet.Font.medium(13, relativeTo: .footnote))
            .foregroundColor(Velvet.Color.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier(id)
    }

    private func askButton(_ title: String, id: String) -> some View {
        Button {
            asked += 1
        } label: {
            Text(title)
                .font(Velvet.Font.semibold(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.text)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 16)
                .velvetCard()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func heading(_ title: String) -> some View {
        Text(title.uppercased())
            .font(Velvet.Font.caps)
            .foregroundColor(Velvet.Color.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func group(_ title: String, _ songs: [LinkedSong]) -> some View {
        if !songs.isEmpty {
            let all = expanded.contains(title)
            VStack(spacing: 0) {
                heading(title)
                ForEach(all ? songs : Array(songs.prefix(SongLinkRules.shownPerGroup))) { song in
                    row(song)
                }
                if !all && songs.count > SongLinkRules.shownPerGroup {
                    Button {
                        expanded.insert(title)
                    } label: {
                        Text("Show all \(songs.count)")
                            .font(Velvet.Font.semibold(14, relativeTo: .footnote))
                            .foregroundColor(Velvet.Color.text)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("songLinksShowAll.\(title)")
                }
            }
            .velvetCard()
        }
    }

    // A song in the library plays; any other opens its MusicBrainz page.
    private func row(_ song: LinkedSong) -> some View {
        let owned = model.library[song.id]
        let under = [song.artist, song.year.map { String($0) } ?? "", song.release ? "the whole release" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let action = owned == nil ? "Open on MusicBrainz" : "Play"
        return Button {
            if let owned {
                player.play(tracks: [owned], from: 0)
            } else if let page = song.page {
                openURL(page)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(Velvet.Font.semibold(16, relativeTo: .body))
                    .foregroundColor(Velvet.Color.text)
                if !under.isEmpty {
                    Text(under)
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.muted)
                }
                Label(action, systemImage: owned == nil ? "arrow.up.right.square" : "play.fill")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.text)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(song.title), \(under), \(action)")
        .accessibilityIdentifier("songLink.\(song.title)")
    }

    @ViewBuilder
    private func credits(_ groups: [CreditGroup]) -> some View {
        if !groups.isEmpty {
            VStack(spacing: 0) {
                heading("Credits")
                ForEach(groups, id: \.role) { group in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.role)
                            .font(Velvet.Font.medium(13, relativeTo: .footnote))
                            .foregroundColor(Velvet.Color.muted)
                        Text(group.names.joined(separator: ", "))
                            .font(Velvet.Font.medium(16, relativeTo: .body))
                            .foregroundColor(Velvet.Color.text)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("songCredit.\(group.role)")
                }
            }
            .velvetCard()
        }
    }
}
