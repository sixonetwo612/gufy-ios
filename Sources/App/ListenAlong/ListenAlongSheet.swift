import SwiftUI

// Batch 9c (B2): start sharing (code + share link) or join a friend's code; while on, who listens and the reactions bar.
struct ListenAlongSheet: View {
    var initialCode: String = ""
    @EnvironmentObject private var model: ListenAlongModel
    @State private var typed = ""
    @State private var triedInitial = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch model.role {
                    case .none: idle
                    case .host: hosting
                    case .listener: listening
                    }
                    if let message = model.message {
                        Text(message)
                            .font(Velvet.Font.medium(13, relativeTo: .footnote))
                            .foregroundColor(Velvet.Color.muted)
                            .accessibilityIdentifier("listenMessage")
                    }
                }
                .padding(20)
            }
            .background(VelvetBackground(tint: nil))
            .navigationTitle("Listen along")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("listenAlongSheet")
        .onAppear {
            if typed.isEmpty { typed = initialCode }
            // Opened by a link: join once, by itself.
            if !triedInitial, !initialCode.isEmpty, model.role == .none {
                triedInitial = true
                Task { _ = await model.join(code: initialCode) }
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(Velvet.Font.medium(15, relativeTo: .subheadline))
            .foregroundColor(Velvet.Color.muted)
    }

    // Not sharing or listening.
    private var idle: some View {
        VStack(alignment: .leading, spacing: 16) {
            line("Friends hear what you play, in time with you.")
            Button { Task { await model.startSharing() } } label: {
                Text(model.busy ? "Starting..." : "Let friends listen")
            }
            .buttonStyle(VelvetPillStyle(filled: true))
            .disabled(model.busy)
            .accessibilityIdentifier("listenShareButton")

            line("Or type the code a friend shows you.")
            TextField("Code", text: $typed)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(Velvet.Font.bold(24, relativeTo: .title2))
                .foregroundColor(Velvet.Color.text)
                .padding(14)
                .velvetCard()
                .accessibilityIdentifier("listenCodeField")
                .onSubmit { join() }
            Button { join() } label: { Text(model.busy ? "Joining..." : "Join") }
                .buttonStyle(VelvetPillStyle(filled: true))
                .disabled(model.busy || PartyLink.code(typed) == nil)
                .accessibilityIdentifier("listenJoinButton")
        }
    }

    private func join() {
        let wanted = typed
        Task { _ = await model.join(code: wanted) }
    }

    // Sharing: the code, the link, who listens.
    private var hosting: some View {
        VStack(alignment: .leading, spacing: 16) {
            line("Friends can join with this code:")
            Text(model.code ?? "")
                .font(Velvet.Font.bold(40, relativeTo: .largeTitle))
                .foregroundColor(Velvet.Color.text)
                .accessibilityIdentifier("listenCodeLabel")
            if let url = model.shareURL {
                ShareLink(item: url) { Label("Share link", systemImage: "square.and.arrow.up") }
                    .buttonStyle(VelvetPillStyle(filled: false))
                    .accessibilityIdentifier("listenShareLink")
            }
            let listeners = model.listeners
            Text(listeners.isEmpty ? "Nobody is listening yet" : "Listening: " + listeners.joined(separator: ", "))
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
                .accessibilityIdentifier("listenMembers")
            reactionsBar
            Button { Task { await model.stopSharing() } } label: { Text("Stop sharing") }
                .buttonStyle(VelvetPillStyle(filled: false))
                .accessibilityIdentifier("listenStopButton")
        }
    }

    // Listening to a friend.
    private var listening: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Listening with \(model.hostName ?? "a friend")")
                .font(Velvet.Font.bold(22, relativeTo: .title3))
                .foregroundColor(Velvet.Color.text)
                .accessibilityIdentifier("listenStatus")
            if let song = model.songText {
                Text(song)
                    .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("listenSong")
            }
            reactionsBar
            Button { model.leave() } label: { Text("Leave") }
                .buttonStyle(VelvetPillStyle(filled: false))
                .accessibilityIdentifier("listenLeaveButton")
        }
    }

    private var reactionsBar: some View {
        HStack(spacing: 8) {
            ForEach(Reaction.allCases) { reaction in
                Button { model.react(reaction) } label: {
                    Text(reaction.emoji)
                        .font(.system(size: 28))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(reaction.rawValue)
                .accessibilityIdentifier("react-\(reaction.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("listenReactions")
    }
}
