import SwiftUI

// Settings > Gufy server: the server addresses, sign in or create an account, sign out.
// TODO(server): the full page.
struct GufyAccountView: View {
    @EnvironmentObject private var account: GufyAccountModel

    var body: some View {
        List {
            Text(account.statusText)
        }
        .navigationTitle("Gufy server")
    }
}
