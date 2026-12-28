import SwiftUI

// "Made for you" as its own page, opened from a look's Home: the classic Home's mix cards, and below
// them its Release radar shelf.
struct MadeForYouPage: View {
    @EnvironmentObject private var mixes: MixesModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    VelvetBackPill()
                    Text("Made for you")
                        .font(Velvet.Font.pageTitle)
                        .foregroundColor(Velvet.Color.text)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 20)

                photoDoor

                if mixes.shownMixes.isEmpty {
                    Text("No mixes yet, so play a few songs and they will show up here.")
                        .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                        .padding(.horizontal, 20)
                } else {
                    MadeForYouGrid()
                }

                ReleaseRadarShelf()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
        .velvetPlayerWash()
        .dynamicTypeSize(...SkinTextScale.limit)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }

    // The door to "Soundtrack this".
    private var photoDoor: some View {
        NavigationLink(value: PageRoute.photoMix) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Soundtrack this")
                        .font(Velvet.Font.bold(17, relativeTo: .body))
                        .foregroundColor(Velvet.Color.text)
                    Text("A photo in, a mix out")
                        .font(Velvet.Font.medium(14, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Velvet.Color.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Velvet.Shape.card, style: .continuous).fill(Velvet.Color.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .accessibilityIdentifier("photoMixDoor")
    }
}
