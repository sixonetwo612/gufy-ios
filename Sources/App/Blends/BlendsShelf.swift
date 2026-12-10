import SwiftUI

// Batch 9c (B3): Home shelf "Blends": a tile per blend (and invites), "+" to make one. Hidden unless
// BlendsModel.canUse and Batch9Keys.blendsShelf is on.
struct BlendsShelf: View {
    @EnvironmentObject private var blends: BlendsModel
    @EnvironmentObject private var account: GufyAccountModel
    @AppStorage(Batch9Keys.blendsShelf) private var enabled = Batch9Keys.blendsShelfDefault
    @State private var showCreate = false
    @State private var tasteById: [String: Int] = [:]

    // The shelf shows when allowed; a tiny VStack keeps the .task alive even while hidden.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if enabled && blends.canUse { shelf }
        }
        .task(id: enabled && blends.canUse) {
            guard enabled && blends.canUse else { return }
            await blends.refresh()
            await loadTaste()
        }
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            VelvetSectionTitle("Blends").accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(blends.blends) { blend in
                        if blend.joined { joinedTile(blend) } else { inviteTile(blend) }
                    }
                    newTile
                }
                .padding(.horizontal, 20)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("blendsShelf")
        .sheet(isPresented: $showCreate) {
            BlendCreateSheet()
        }
    }

    // Names of the other members (joined ones for a joined blend).
    static func title(_ blend: BlendSummary, me: String?) -> String {
        let others = blend.members.filter { $0.username.lowercased() != "me" && $0.username.lowercased() != me?.lowercased() && ($0.joined || !blend.joined) }
        let names = others.map(\.username)
        if names.isEmpty { return "Blend" }
        if names.count <= 2 { return "Blend with " + names.joined(separator: " and ") }
        return "Blend with \(names[0]) and \(names.count - 1) more"
    }

    private func tileBackground() -> some View {
        RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous).fill(Color.white.opacity(0.06))
    }

    private func joinedTile(_ blend: BlendSummary) -> some View {
        NavigationLink {
            BlendPage(blend: blend)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "circle.hexagongrid.fill")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
                Spacer(minLength: 0)
                Text(Self.title(blend, me: account.username))
                    .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(tasteById[blend.id].map { "\($0)% match" } ?? "This week's mix")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
            }
            .frame(width: 150, height: 130, alignment: .leading)
            .padding(14)
            .background(tileBackground())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("blendTile-\(blend.id)")
    }

    private func inviteTile(_ blend: BlendSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "envelope.fill")
                .font(.system(size: 22))
                .foregroundColor(.white)
            Spacer(minLength: 0)
            Text("Blend with \(blend.invitedBy ?? "a friend")")
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .foregroundColor(.white)
                .lineLimit(2)
            HStack(spacing: 14) {
                Button("Join") { Task { await blends.join(id: blend.id) } }
                    .font(Velvet.Font.semibold(14, relativeTo: .body))
                    .foregroundColor(.white)
                    .accessibilityIdentifier("blendJoin-\(blend.id)")
                Button("Not now") { Task { await blends.leave(id: blend.id) } }
                    .font(Velvet.Font.medium(14, relativeTo: .body))
                    .foregroundColor(Velvet.Color.muted)
                    .accessibilityIdentifier("blendDecline-\(blend.id)")
            }
            .buttonStyle(.plain)
        }
        .frame(width: 150, height: 130, alignment: .leading)
        .padding(14)
        .background(tileBackground())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("blendTile-\(blend.id)")
    }

    private var newTile: some View {
        Button { showCreate = true } label: {
            VStack {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.white)
                Text("New blend")
                    .font(Velvet.Font.medium(12, relativeTo: .caption))
                    .foregroundColor(Velvet.Color.muted)
            }
            .frame(width: 100, height: 130)
            .padding(14)
            .background(tileBackground())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New blend")
        .accessibilityIdentifier("newBlendButton")
    }

    // Taste match per joined blend, from this week's kept mix (one small call each, only when the shelf shows).
    private func loadTaste() async {
        var found: [String: Int] = [:]
        for blend in blends.blends where blend.joined {
            if let match = await blends.weeklyMix(id: blend.id)?.tasteMatch { found[blend.id] = match }
        }
        tasteById = found
    }
}
