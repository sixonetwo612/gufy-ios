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

                if mixes.shownMixes.isEmpty {
                    Text("No mixes yet, so play a few songs and they will show up here.")
                        .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                        .foregroundColor(Velvet.Color.muted)
                        .padding(.horizontal, 20)
                } else {
                    MadeForYouShelf(showsTitle: false)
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
}
