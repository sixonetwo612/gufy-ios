import SwiftUI

// Batch 9c (B3): one blend: who is in it, how well the tastes match, this week's mix and Play.
struct BlendPage: View {
    let blend: BlendSummary
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blends: BlendsModel
    @EnvironmentObject private var account: GufyAccountModel
    @Environment(\.dismiss) private var dismiss
    @State private var mix: BlendMix?
    @State private var loaded = false
    @State private var ownedKeys: Set<String> = []   // worked out once per mix (matching the library is slow)

    private func findOwned() -> Set<String> {
        guard let mix else { return [] }
        let wanted = mix.songs.map { WantedSong(title: $0.title, artist: $0.artist, album: $0.album) }
        let found = ImportMatch.Index(tracks: model.index.tracks).match(wanted)
        return Set(found.indices.filter { found[$0] != nil }.map { rowKey(mix.songs[$0], $0) })
    }

    private func rowKey(_ song: BlendMixSong, _ n: Int) -> String { "\(n)|\(song.title)|\(song.artist)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(BlendsShelf.title(blend, me: account.username))
                    .font(Velvet.Font.semibold(24, relativeTo: .title2))
                    .foregroundColor(.white)
                    .accessibilityAddTraits(.isHeader)
                members
                if let mix {
                    if let match = mix.tasteMatch {
                        Text("Taste match \(match)%")
                            .font(Velvet.Font.semibold(17, relativeTo: .headline))
                            .foregroundColor(.white)
                            .accessibilityIdentifier("blendTasteMatch")
                    }
                    if let line = togetherLine(mix) {
                        Text(line)
                            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.muted)
                            .accessibilityIdentifier("blendTogether")
                    }
                    HStack {
                        Text("This week's mix")
                            .font(Velvet.Font.semibold(18, relativeTo: .headline))
                            .foregroundColor(.white)
                        Spacer()
                        Button {
                            Task { await blends.play(mix) }
                        } label: {
                            Image(systemName: "play.circle.fill").font(.system(size: 44)).foregroundColor(.white)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play this week's mix")
                        .accessibilityIdentifier("blendPlayButton")
                    }
                    songList(mix)
                } else if loaded {
                    Text("The mix is not ready yet.")
                        .font(Velvet.Font.medium(14, relativeTo: .body))
                        .foregroundColor(Velvet.Color.muted)
                } else {
                    ProgressView()
                }
                if let message = blends.message {
                    Text(message)
                        .font(Velvet.Font.medium(13, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .accessibilityIdentifier("blendMessage")
                }
                Button(role: .destructive) {
                    Task { await blends.leave(id: blend.id); dismiss() }
                } label: {
                    Text("Leave blend")
                        .font(Velvet.Font.medium(15, relativeTo: .body))
                }
                .accessibilityIdentifier("blendLeaveButton")
            }
            .padding(20)
        }
        .navigationTitle("Blend")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("blendPage")
        .task {
            blends.clearMessage()
            mix = await blends.weeklyMix(id: blend.id)
            ownedKeys = findOwned()
            loaded = true
        }
    }

    private var members: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(blend.members, id: \.username) { member in
                Text(member.joined ? member.username : "\(member.username) (invited)")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(member.joined ? .white : Velvet.Color.muted)
            }
        }
    }

    private func togetherLine(_ mix: BlendMix) -> String? {
        if let song = mix.togetherSong { return "You both love \(song.title) by \(song.artist)" }
        if let artist = mix.togetherArtist { return "You both love \(artist)" }
        return nil
    }

    private func songList(_ mix: BlendMix) -> some View {
        let owned = ownedKeys
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(mix.songs.enumerated()), id: \.offset) { n, song in
                let have = owned.contains(rowKey(song, n))
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(Velvet.Font.semibold(15, relativeTo: .body))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(have ? song.artist : "\(song.artist) · Not in your library")
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .lineLimit(1)
                }
                .opacity(have ? 1 : 0.45)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("blendSong-\(n)")
            }
        }
    }
}
