import SwiftUI

// Settings > Gufy server: the server addresses, sign in or create an account, sign out.
struct GufyAccountView: View {
    @EnvironmentObject private var account: GufyAccountModel
    @State private var name = ""
    @State private var password = ""
    @State private var inviteCode = ""
    @State private var confirmSignOut = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if account.username != nil {
                    signedInCard
                }
                addressCard
                if account.username == nil {
                    loginCard
                    buttons
                    if let problem = account.errorText {
                        Text(problem)
                            .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("gufyError")
                    }
                } else {
                    signOutButton
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .velvetBackground(nil)
        .navigationTitle("Gufy server")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
        .onDisappear { account.saveAddresses() }
        .confirmationDialog("Sign out of your server?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { account.signOut() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Listens waiting on this phone will be removed.")
        }
    }

    // MARK: pieces

    private var signedInCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Signed in as \(account.username ?? "")")
                .font(Velvet.Font.semibold(18, relativeTo: .headline))
                .foregroundColor(Velvet.Color.text)
                .accessibilityIdentifier("gufySignedInAs")
            if let where_ = account.addressInUse {
                Text("Using your \(where_) address")
                    .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("gufyAddressInUse")
            }
            Text(waitingText)
                .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.muted)
                .accessibilityIdentifier("gufyListensWaiting")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .velvetCard()
    }

    private var waitingText: String {
        switch account.listensWaiting {
        case 0: return "No listens waiting to be sent"
        case 1: return "1 listen waiting to be sent"
        default: return "\(account.listensWaiting) listens waiting to be sent"
        }
    }

    private var addressCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("Home address", text: $account.homeText, id: "gufyHomeField",
                  prompt: "http://192.168.1.10:6612", secure: false)
            Divider().overlay(Velvet.Color.rule)
            field("Away address (optional)", text: $account.awayText, id: "gufyAwayField",
                  prompt: "https://gufy.example.com", secure: false)
            Text("Home is used when your server answers there, otherwise Away. Away must start with https://")
                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.faint)
        }
        .padding(16)
        .velvetCard()
        .onSubmit { account.saveAddresses() }
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("Username", text: $name, id: "gufyUsernameField", prompt: "Username", secure: false)
            Divider().overlay(Velvet.Color.rule)
            field("Password", text: $password, id: "gufyPasswordField", prompt: "Password", secure: true)
            Divider().overlay(Velvet.Color.rule)
            field("Invite code", text: $inviteCode, id: "gufyInviteField", prompt: "Invite code", secure: false)
            Text("The invite code is only needed to create a new account.")
                .font(Velvet.Font.medium(13, relativeTo: .footnote))
                .foregroundColor(Velvet.Color.faint)
        }
        .padding(16)
        .velvetCard()
    }

    private var buttons: some View {
        let ready = !name.isEmpty && !password.isEmpty && !account.isWorking
        return HStack(spacing: 12) {
            Button(action: {
                account.signIn(username: name, password: password)
            }) {
                workingLabel("Sign in")
            }
            .buttonStyle(VelvetPillStyle(filled: true))
            .accessibilityIdentifier("gufySignIn")

            Button(action: {
                account.createAccount(username: name, password: password, inviteCode: inviteCode)
            }) {
                workingLabel("Create account")
            }
            .buttonStyle(VelvetPillStyle(filled: false))
            .accessibilityIdentifier("gufyCreateAccount")
        }
        .disabled(!ready)
        .opacity(ready ? 1 : 0.5)
        .frame(maxWidth: .infinity)
    }

    // "Sign in", or a spinner while the call runs.
    @ViewBuilder
    private func workingLabel(_ title: String) -> some View {
        if account.isWorking {
            ProgressView().controlSize(.small)
        } else {
            Text(title)
        }
    }

    private var signOutButton: some View {
        Button(role: .destructive) {
            confirmSignOut = true
        } label: {
            Group {
                if account.isWorking {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Sign out")
                }
            }
            .font(Velvet.Font.semibold(16, relativeTo: .body))
            .foregroundColor(.red)
            .frame(maxWidth: .infinity, minHeight: 48)
            .velvetCard()
        }
        .disabled(account.isWorking)
        .accessibilityIdentifier("gufySignOut")
    }

    // One labelled text box. Addresses and names take no capital letters or corrections.
    private func field(_ title: String, text: Binding<String>, id: String, prompt: String, secure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Velvet.Font.bold(12, relativeTo: .caption))
                .foregroundColor(Velvet.Color.muted)
            Group {
                if secure {
                    SecureField(prompt, text: text)
                } else {
                    TextField(prompt, text: text)
                }
            }
            .font(Velvet.Font.medium(17, relativeTo: .body))
            .foregroundColor(Velvet.Color.text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .keyboardType(title.contains("address") ? .URL : .default)
            .accessibilityIdentifier(id)
        }
    }
}
