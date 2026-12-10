import SwiftUI

// Batch 9c (B3): make a blend: pick 1 to 9 friends, or type a username (someone you follow).
struct BlendCreateSheet: View {
    @EnvironmentObject private var friends: FriendsModel
    @EnvironmentObject private var blends: BlendsModel
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var typed = ""

    // Picked friends plus the typed name (no repeats, ignoring capitals).
    private var names: [String] {
        var out: [String] = []
        var seen = Set<String>()
        let extra = typed.trimmingCharacters(in: .whitespaces)
        for name in friends.friends.map(\.username).filter({ picked.contains($0) }) + (extra.isEmpty ? [] : [extra]) {
            if seen.insert(name.lowercased()).inserted { out.append(name) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            Form {
                if !friends.friends.isEmpty {
                    Section("Friends") {
                        ForEach(friends.friends) { friend in
                            Button {
                                if picked.contains(friend.username) { picked.remove(friend.username) } else { picked.insert(friend.username) }
                            } label: {
                                HStack {
                                    Text(friend.username).foregroundColor(.primary)
                                    Spacer()
                                    if picked.contains(friend.username) { Image(systemName: "checkmark") }
                                }
                            }
                            .accessibilityIdentifier("blendPick-\(friend.username)")
                        }
                    }
                }
                Section("Or type a username") {
                    TextField("Username", text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("blendUsernameField")
                }
                if let message = blends.message {
                    Section { Text(message).accessibilityIdentifier("blendCreateMessage") }
                }
                Section {
                    Button("Make blend") {
                        Task {
                            if await blends.create(with: names) != nil { dismiss() }
                        }
                    }
                    .disabled(names.isEmpty || names.count > 9 || blends.busy)
                    .accessibilityIdentifier("makeBlendButton")
                }
            }
            .navigationTitle("New blend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task {
                blends.clearMessage()
                await friends.refresh()
            }
        }
    }
}
