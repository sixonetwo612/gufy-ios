import SwiftUI

// Batch 9c (B1): a small sheet to follow someone by exact username (opened from the Home shelf).
struct AddFriendSheet: View {
    @EnvironmentObject private var friends: FriendsModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Username", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("addFriendSheetField")
                    Button("Add") {
                        Task { if await friends.add(username: name) { dismiss() } }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || friends.busy)
                    .accessibilityIdentifier("addFriendSheetSubmit")
                } footer: {
                    Text("Type their exact Gufy username.")
                        .footerText()
                }
                if let message = friends.message {
                    Text(message)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("friendsMessage")
                }
            }
            .navigationTitle("Add a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { friends.clearMessage() }
        }
    }
}
