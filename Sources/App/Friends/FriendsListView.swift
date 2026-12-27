import SwiftUI

// Batch 9c (B1): Settings > Friends: the people I follow, add by exact username, swipe to remove.
struct FriendsListView: View {
    @EnvironmentObject private var friends: FriendsModel
    @State private var name = ""

    var body: some View {
        List {
            if !friends.canUse {
                Text("Sign in to your Gufy server to add friends")
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("friendsSignedOut")
            } else {
                Section("Add a friend") {
                    TextField("Username", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("addFriendField")
                    Button("Add") {
                        Task { if await friends.add(username: name) { name = "" } }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || friends.busy)
                    .accessibilityIdentifier("addFriendSubmit")
                    if let message = friends.message {
                        Text(message)
                            .foregroundColor(.secondary)
                            .accessibilityIdentifier("friendsMessage")
                    }
                }
                Section("Following") {
                    if friends.friends.isEmpty {
                        Text("You follow no one yet").foregroundColor(.secondary)
                    }
                    ForEach(friends.friends) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.username)
                            Text(row.playing.map { "\($0.title) — \($0.artist)" } ?? "Not playing")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("friendRow-\(row.username)")
                    }
                    .onDelete { offsets in
                        let names = offsets.map { friends.friends[$0].username }
                        Task { for name in names { await friends.remove(username: name) } }
                    }
                }
            }
        }
        .navigationTitle("Friends")
        .onAppear { friends.clearMessage() }
        .task { await friends.refresh() }
    }
}
