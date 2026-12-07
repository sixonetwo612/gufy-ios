import SwiftUI

// A guest's screen (a person with the app, in someone else's party): what plays, the queue with vote buttons, and adding songs of
// the host's library. It looks at the party every few seconds only while it is on screen and the app is in front. Plays nothing here.
struct PartyGuestView: View {
    @EnvironmentObject private var party: PartyModel
    @State private var typed = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                nowPlaying
                queue
                adding
                if let message = party.message {
                    Text(message)
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.muted)
                        .accessibilityIdentifier("partyMessage")
                }
                Button { party.leave() } label: { Text("Leave party") }
                    .buttonStyle(VelvetPillStyle(filled: false))
                    .accessibilityIdentifier("partyLeave")
            }
            .padding(20)
        }
        .onAppear { party.guestScreenChanged(visible: true) }
        .onDisappear { party.guestScreenChanged(visible: false) }
    }

    private var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(party.view?.hostName ?? "")'s party")
                .font(Velvet.Font.caps)
                .foregroundColor(Velvet.Color.muted)
            if let song = party.view?.song {
                Text(song.title)
                    .font(Velvet.Font.serif(26, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.text)
                Text(song.artist)
                    .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
            } else {
                Text("Nothing is playing yet")
                    .font(Velvet.Font.serif(22, relativeTo: .title2))
                    .foregroundColor(Velvet.Color.text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .velvetCard(radius: Velvet.Shape.hero)
        .accessibilityIdentifier("partyNowPlaying")
    }

    private var queue: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Up next")
                .font(Velvet.Font.shelfTitle)
                .foregroundColor(Velvet.Color.text)
            let items = party.view?.items ?? []
            if items.isEmpty {
                Text("Nothing yet. Add a song below.")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
            }
            LazyVStack(spacing: 8) {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                                .foregroundColor(Velvet.Color.text)
                                .lineLimit(1)
                            Text("\(item.artist) · added by \(item.by)")
                                .font(Velvet.Font.medium(12, relativeTo: .caption))
                                .foregroundColor(Velvet.Color.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                        if item.mine {
                            Button { Task { await party.remove(item) } } label: {
                                Image(systemName: "xmark.circle")
                                    .font(.title3)
                                    .foregroundColor(Velvet.Color.muted)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel("Take back \(item.title)")
                            .accessibilityIdentifier("partyRemove_\(item.id)")
                        }
                        Button { Task { await party.toggleVote(item) } } label: {
                            HStack(spacing: 6) {
                                Image(systemName: item.voted ? "hand.thumbsup.fill" : "hand.thumbsup")
                                Text("\(item.votes)").font(Velvet.Font.bold(16, relativeTo: .body))
                            }
                            .foregroundColor(item.voted ? Velvet.Color.primary : Velvet.Color.muted)
                            .frame(minWidth: 56, minHeight: 44)
                        }
                        .accessibilityLabel(item.voted ? "Take back your vote" : "Vote")
                        .accessibilityValue("\(item.votes)")
                        .accessibilityIdentifier("partyVote_\(item.id)")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .velvetCard()
                }
            }
            .accessibilityIdentifier("partyQueue")
        }
    }

    private var adding: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add a song")
                .font(Velvet.Font.shelfTitle)
                .foregroundColor(Velvet.Color.text)
            if let left = party.view?.me.left {
                Text(left == 0 ? "You can't add more right now" : "You can add \(left) more")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("partyLeft")
            }
            TextField("Search the host's songs", text: $typed)
                .autocorrectionDisabled()
                .font(Velvet.Font.medium(16, relativeTo: .body))
                .foregroundColor(Velvet.Color.text)
                .padding(12)
                .velvetCard()
                .onChange(of: typed) { _, text in party.search(text) }
                .accessibilityIdentifier("partySearch")
            ForEach(party.results, id: \.key) { song in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.text)
                            .lineLimit(1)
                        Text(song.artist)
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(Velvet.Color.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Add") { Task { await party.add(song) } }
                        .buttonStyle(VelvetPillStyle(filled: true))
                        .accessibilityIdentifier("partyAdd_\(song.key)")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .velvetCard()
            }
        }
    }
}
