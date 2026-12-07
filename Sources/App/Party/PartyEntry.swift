import SwiftUI

// Batch 5b: the Home card that starts or opens a party (host), or joins one by code (guest with the app).
// Shown when signed in to the Gufy server (and always in a -FakeParty run).
struct PartyEntry: View {
    @EnvironmentObject private var party: PartyModel
    @EnvironmentObject private var account: GufyAccountModel
    @State private var showHost = false
    @State private var showJoin = false

    var body: some View {
        Group {
            if party.isFake || account.username != nil {
                card
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            if party.isHosting {
                Button { showHost = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "party.popper.fill")
                            .font(.title3)
                            .foregroundColor(Velvet.Color.primary)
                        Text("Party on · \(party.view?.guests.count ?? 0) guests")
                            .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.text)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(Velvet.Color.faint)
                    }
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("partyOpen")
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "party.popper")
                        .font(.title3)
                        .foregroundColor(Velvet.Color.muted)
                    Text("Party")
                        .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.text)
                    Spacer()
                }
                HStack(spacing: 10) {
                    Button {
                        Task {
                            await party.startParty()
                            if party.isHosting { showHost = true }
                        }
                    } label: {
                        Text(party.busy ? "Starting..." : "Start a party")
                    }
                    .buttonStyle(VelvetPillStyle(filled: true))
                    .disabled(party.busy)
                    .accessibilityIdentifier("partyStart")

                    Button { showJoin = true } label: { Text("Join a party") }
                        .buttonStyle(VelvetPillStyle(filled: false))
                        .accessibilityIdentifier("partyJoinEntry")
                }
                if let message = party.message {
                    Text(message)
                        .font(Velvet.Font.medium(13, relativeTo: .footnote))
                        .foregroundColor(Velvet.Color.muted)
                        .accessibilityIdentifier("partyMessage")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .velvetCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("partyEntry")
        .navigationDestination(isPresented: $showHost) { PartyHostView() }
        .sheet(isPresented: $showJoin) { PartyJoinSheet(initialCode: "") }
    }
}

// The sheet for joining a party: a code field and Join; once joined it turns into the guest screen.
// Opened from the Home card, or by a party link (gufy://party/CODE or the party page's address) with the code filled in.
struct PartyJoinSheet: View {
    let initialCode: String
    @EnvironmentObject private var party: PartyModel
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            Group {
                if party.role == .guest {
                    PartyGuestView()
                } else {
                    form
                }
            }
            .background(VelvetBackground(tint: nil))
            .navigationTitle(party.role == .guest ? "Party" : "Join a party")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDragIndicator(.visible)
        .onAppear { if typed.isEmpty { typed = initialCode } }
        .onDisappear { party.leave() }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Type the party code the host shows.")
                .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.muted)
            TextField("Party code", text: $typed)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(Velvet.Font.bold(24, relativeTo: .title2))
                .foregroundColor(Velvet.Color.text)
                .padding(14)
                .velvetCard()
                .accessibilityIdentifier("partyJoinCode")
                .onSubmit { join() }
            Button { join() } label: { Text(party.busy ? "Joining..." : "Join") }
                .buttonStyle(VelvetPillStyle(filled: true))
                .disabled(party.busy || PartyLink.code(typed) == nil)
                .accessibilityIdentifier("partyJoin")
            if let message = party.message {
                Text(message)
                    .font(Velvet.Font.medium(13, relativeTo: .footnote))
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("partyMessage")
            }
            Spacer()
        }
        .padding(20)
    }

    private func join() {
        Task { _ = await party.join(typed: typed) }
    }
}
