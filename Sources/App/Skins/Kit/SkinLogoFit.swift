import SwiftUI

// A look's title logo, as large as the frame the look gives it (aspect kept).
// Classic keeps its own ArtLogoView with the fixed 90 pt box.
struct SkinLogoFit: View {
    let logo: ArtLogo
    let title: String
    let source: ArtFileSource
    var skin: LookSkin = .classic
    var titleSize: CGFloat = 34

    var body: some View {
        content
            // inside a scroll view no height is offered: then use the usual 90 pt
            .frame(idealHeight: ArtLogoView.maxHeight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("artLogo")
    }

    @ViewBuilder private var content: some View {
        if let asset = ArtLogoView.asset(logo, videoAllowed: source.videoAllowed),
           asset.aspect.isFinite, asset.aspect > 0 {
            Color.clear
                .aspectRatio(CGFloat(asset.aspect), contentMode: .fit)
                .overlay {
                    ArtAssetView(asset: asset, source: source, contentMode: .fit) { titleText }
                }
        } else {
            titleText
        }
    }

    private var titleText: some View {
        Text(title)
            .font(.skin(skin, size: titleSize, weight: .bold, relativeTo: .largeTitle))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.5)
            .lineLimit(2)
    }
}
