import SwiftUI

// Looks as themes: the quick-swap screen, opened by holding the Now Playing background.
// Mockup: gufy_ios-next docs/design/round3/themes/swap.html (out/themes-swap.png).
// The current look is a large thumbnail with dim neighbours; swipe or tap to change it, and the
// change applies at once. The "Shuffle looks" switch of the mockup comes later.
//
// Rules that must always hold:
// - Picking a look applies at once (LookStore.shared.setSkin) to Now Playing, Album and Home.
// - Unbuilt looks are shown but cannot be picked (marked "Soon").
// - Identifiers: lookSwap (root), swap.<skin name> (each tray item), swapDone, swapFollowEra.
struct LookSwapView: View {
    let close: () -> Void

    // The look in the middle of the pager (may be an unbuilt one that is only being looked at).
    @State private var position: LookSkin?

    init(close: @escaping () -> Void) {
        self.close = close
        _position = State(initialValue: LookStore.shared.skin)
    }

    var body: some View {
        WithNowPlayingModel { model in
            screen(model)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookSwap")
    }

    private func screen(_ model: NowPlayingScreenModel) -> some View {
        let store = LookStore.shared
        let shown = position ?? store.skin
        let follow = Binding(get: { store.skinFollowsEra }, set: { store.setSkinFollowsEra($0) })
        return GeometryReader { geo in
            let big = bigWidth(geo.size)
            VStack(spacing: 14) {
                header
                pager(model, width: big, screenWidth: geo.size.width)
                nameBlock(shown)
                Toggle("Look follows the era", isOn: follow)
                    .font(.system(size: 17, weight: .medium))
                    .tint(model.era.tintColor(or: .accentColor))
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .frame(minHeight: 48)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("swapFollowEra")
                tray(model, shown: shown)
            }
            .padding(.vertical, 8)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(SkinBlurredCover(era: model.era, darken: 0.6).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: position) { _, new in
            // Paging to a built look applies it at once; an unbuilt one is only looked at.
            if let new, new.isBuilt, new != LookStore.shared.skin { LookStore.shared.setSkin(new) }
        }
    }

    // How wide the big thumbnail is: limited by the width and by the height left over.
    private func bigWidth(_ size: CGSize) -> CGFloat {
        let byHeight = max(150, (size.height - 380) * 390 / 844)
        return min(size.width * 0.62, byHeight)
    }

    private var header: some View {
        HStack {
            Text("Looks")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
            Spacer()
            Button(action: close) {
                Text("Done")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
            }
            .accessibilityIdentifier("swapDone")
        }
        .padding(.horizontal, 20)
    }

    private func pager(_ model: NowPlayingScreenModel, width: CGFloat, screenWidth: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 18) {
                ForEach(LookSkin.allCases) { skin in
                    SkinThumbnail(skin: skin, model: model, width: width)
                        .scrollTransition(.animated(.easeOut(duration: 0.2))) { content, phase in
                            content
                                .opacity(phase.isIdentity ? 1 : 0.4)
                                .scaleEffect(phase.isIdentity ? 1 : 0.88)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { position = skin } }
                        .id(skin)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, max(0, (screenWidth - width) / 2), for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $position)
        .frame(height: width * 844 / 390)
    }

    private func nameBlock(_ skin: LookSkin) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Spacer().frame(maxWidth: .infinity)
                Text(skin.title)
                    .font(.skin(skin, size: 36, weight: .bold, relativeTo: .largeTitle))
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(skin == .classic ? "" : "\(skin.number) of \(LookSkin.looks.count)")
                    .font(.system(size: 15).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            Text(skin.isBuilt ? skin.tagline : "\(skin.tagline) (Soon)")
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
        }
        .padding(.horizontal, 20)
    }

    private func tray(_ model: NowPlayingScreenModel, shown: LookSkin) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(LookSkin.allCases) { skin in
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { position = skin }
                            // Apply right away too, not only when the pager settles.
                            if skin.isBuilt, skin != LookStore.shared.skin { LookStore.shared.setSkin(skin) }
                        } label: {
                            SkinThumbnail(skin: skin, model: model, width: 46)
                                .opacity(skin.isBuilt ? 1 : 0.5)
                                .padding(3)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(model.era.tintColor(or: .white), lineWidth: shown == skin ? 2 : 0)
                                )
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())   // the thumbnail itself ignores touches; the tile must not
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(skin.title)
                        .accessibilityIdentifier("swap.\(skin.rawValue)")
                        .id(skin)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
            .frame(height: 46 * 844 / 390 + 22)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .padding(.horizontal, 12)
            .onChange(of: shown) { _, new in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(new, anchor: .center) }
            }
        }
    }
}
