import SwiftUI

// Looks as themes: the 3-column grid of look thumbnails on the Looks settings page.
// Each cell is a button with id skin.<name>; the chosen look has a tinted rim and a check,
// unbuilt looks are dim, say "Soon" and cannot be picked.
struct LookSkinGrid: View {
    let model: NowPlayingScreenModel
    let chosen: LookSkin
    let pick: (LookSkin) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(LookSkin.allCases) { skin in cell(skin) }
        }
        .padding(.vertical, 6)
    }

    private func cell(_ skin: LookSkin) -> some View {
        let selected = chosen == skin
        let tint = model.era.tintColor(or: .accentColor)
        return Button { pick(skin) } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    SkinThumbnail(skin: skin, model: model, width: 92)
                        .opacity(skin.isBuilt ? 1 : 0.55)
                        .overlay(
                            RoundedRectangle(cornerRadius: 52 * 92 / 390, style: .continuous)
                                .strokeBorder(tint, lineWidth: selected ? 3 : 0)
                        )
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.white, tint)
                            .padding(4)
                    }
                }
                Text(skin.title).font(.footnote).foregroundStyle(.primary).lineLimit(1)
                if !skin.isBuilt { Text("Soon").font(.caption2).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(!skin.isBuilt)
        .accessibilityLabel(skin.title)
        .accessibilityIdentifier("skin.\(skin.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
