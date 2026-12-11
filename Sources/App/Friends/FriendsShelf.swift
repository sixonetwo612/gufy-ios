import SwiftUI

// Batch 9c (B1): Home shelf "Friends now playing". Hidden unless FriendsModel.canUse and Batch9Keys.friendsShelf is on.
struct FriendsShelf: View {
    @EnvironmentObject private var friends: FriendsModel
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var player: PlayerModel
    @AppStorage(Batch9Keys.friendsShelf) private var enabled = Batch9Keys.friendsShelfDefault
    @State private var showAdd = false
    @State private var note: String?

    var body: some View {
        if enabled && friends.canUse {
            VStack(alignment: .leading, spacing: 10) {
                Text("Friends now playing")
                    .font(Velvet.Font.medium(20, relativeTo: .title3))
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        if friends.friends.isEmpty {
                            addCard
                        } else {
                            ForEach(friends.friends) { row in card(row) }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                if let note {
                    Text(note)
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.muted)
                        .padding(.horizontal, 20)
                        .accessibilityIdentifier("friendsNote")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("friendsShelf")
            .task { await friends.refresh() }
            .onAppear { friends.shelfVisible(true) }
            .onDisappear { friends.shelfVisible(false) }
            .sheet(isPresented: $showAdd) { AddFriendSheet() }
        }
    }

    private var addCard: some View {
        Button { showAdd = true } label: {
            cardBody(letter: "+", name: "Add friends", line: "Follow someone by username")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addFriendButton")
    }

    private func card(_ row: FriendRow) -> some View {
        Button { play(row) } label: {
            cardBody(letter: String(row.username.prefix(1)).uppercased(), name: row.username,
                     line: row.playing.map { "\($0.title) — \($0.artist)" } ?? "Not playing")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("friendCard-\(row.username)")
    }

    private func cardBody(letter: String, name: String, line: String) -> some View {
        HStack(spacing: 10) {
            Text(letter)
                .font(Velvet.Font.medium(16, relativeTo: .headline))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                    .foregroundColor(.white)
                Text(line)
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
                    .lineLimit(2)
            }
            .frame(maxWidth: 170, alignment: .leading)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    // Plays the friend's song from my own library when I have it.
    private func play(_ row: FriendRow) {
        guard let song = row.playing else { note = nil; return }
        let wanted = WantedSong(title: song.title, artist: song.artist, album: song.album ?? "",
                                seconds: song.duration.map { Double($0) })
        let found = ImportMatch.Index(tracks: app.index.tracks).match([wanted])
        if let track = found.first ?? nil {
            note = nil
            player.play(tracks: [track], from: 0, shuffle: false)
        } else {
            note = "Not in your library"
        }
    }
}
