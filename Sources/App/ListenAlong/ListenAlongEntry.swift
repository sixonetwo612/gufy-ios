import SwiftUI

// Batch 9c (B2): Home row "Listen along" that opens ListenAlongSheet. Hidden unless ListenAlongModel.canUse.
struct ListenAlongEntry: View {
    @EnvironmentObject private var model: ListenAlongModel
    @State private var showSheet = false

    private var subtitle: String {
        switch model.role {
        case .none: return "Share what you play or join a friend"
        case .listener: return "Listening with \(model.hostName ?? "a friend")"
        case .host: return "Friends can join with \(model.code ?? "")"
        }
    }

    var body: some View {
        if model.canUse {
            Button { showSheet = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.2.wave.2.fill")
                        .font(.title3)
                        .foregroundColor(model.role == .none ? Velvet.Color.muted : Velvet.Color.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Listen along")
                            .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                            .foregroundColor(Velvet.Color.text)
                        Text(subtitle)
                            .font(Velvet.Font.medium(12, relativeTo: .caption))
                            .foregroundColor(Velvet.Color.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(Velvet.Font.medium(12, relativeTo: .caption))
                        .foregroundColor(Velvet.Color.faint)
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle())
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .velvetCard()
                .padding(.horizontal, 20)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listenAlongEntry")
            .sheet(isPresented: $showSheet) { ListenAlongSheet() }
        }
    }
}
