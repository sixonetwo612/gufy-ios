import SwiftUI

// Looks as themes: the quick-swap screen, opened by holding the Now Playing background.
// Mockup: gufy_ios-next docs/design/round3/themes/swap.html (out/themes-swap.png).
// The current look is a large thumbnail with dim neighbours; swipe or tap to change it, and the
// change applies at once. Below it two glass capsules sit side by side: "Look follows the era" and
// "Shuffle looks" (at accessibility text sizes they stack). The name row ends in an "N of 13" counter.
//
// Rules that must always hold:
// - Picking a look applies at once (LookStore.shared.setSkin) to Now Playing, Album and Home.
// - Unbuilt looks are shown but cannot be picked (marked "Soon").
// - Shuffle looks is LookStore.skinShuffle; switching it on picks a new look at once, and the pager follows.
// - The pager follows the look when something else changes it (shuffle, a new album starting): it moves only
//   when the new look differs from `applied`, the look this screen itself set last, so a fast swipe is not
//   fought. Classic has no number: no counter is drawn.
// - Identifiers: lookSwap (root), swap.<skin name> (each tray item), swapDone, swapFollowEra, swapShuffle
//   (both real switches), swapCounter ("4 of 13").
struct LookSwapView: View {
    let close: () -> Void

    // The look in the middle of the pager (may be an unbuilt one that is only being looked at).
    @State private var position: LookSkin?

    // The look this screen applied last (so a change that came from elsewhere can be told apart).
    @State private var applied: LookSkin?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(close: @escaping () -> Void) {
        self.close = close
        _position = State(initialValue: LookStore.shared.skin)
        _applied = State(initialValue: LookStore.shared.skin)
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
        let shuffle = Binding(get: { store.skinShuffle }, set: { store.setSkinShuffle($0) })
        let tint = model.era.tintColor(or: .accentColor)
        return GeometryReader { geo in
            let big = bigWidth(geo.size)
            VStack(spacing: 14) {
                header
                pager(model, width: big, screenWidth: geo.size.width)
                nameBlock(shown, model: model)
                switchRow(follow: follow, shuffle: shuffle, tint: tint)
                    .padding(.horizontal, 16)
                tray(model, shown: shown)
            }
            .padding(.vertical, 8)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(SkinBlurredCover(era: model.era, darken: 0.6).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: position) { _, new in
            // Paging to a built look applies it at once; an unbuilt one is only looked at.
            if let new, new.isBuilt, new != LookStore.shared.skin {
                applied = new
                LookStore.shared.setSkin(new)
            }
        }
        .onChange(of: LookStore.shared.skin) { _, new in
            // Another part of the app changed the look (shuffle, a new album): move the pager to it.
            guard new != applied else { return }
            applied = new
            withAnimation(.easeOut(duration: 0.2)) { position = new }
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
                    .stillMaterial(in: Capsule())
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

    // The two switches: side by side, or stacked at accessibility text sizes.
    @ViewBuilder
    private func switchRow(follow: Binding<Bool>, shuffle: Binding<Bool>, tint: Color) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                switchCapsule("Look follows the era", id: "swapFollowEra", isOn: follow, tint: tint)
                switchCapsule("Shuffle looks", id: "swapShuffle", isOn: shuffle, tint: tint)
            }
        } else {
            HStack(spacing: 8) {
                // The short label keeps its full size; the long one takes the rest and shrinks a little.
                switchCapsule("Look follows the era", id: "swapFollowEra", isOn: follow, tint: tint)
                switchCapsule("Shuffle looks", id: "swapShuffle", isOn: shuffle, tint: tint)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    // One glass capsule: the words on the left, a small real switch on the right.
    // Tapping the words flips the switch too, so the whole capsule is a big enough target.
    private func switchCapsule(_ title: String, id: String, isOn: Binding<Bool>, tint: Color) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { isOn.wrappedValue.toggle() }
                .accessibilityHidden(true)   // the switch carries the name for VoiceOver
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(tint)
                .scaleEffect(0.75)
                .frame(width: 48, height: 31)
                .accessibilityIdentifier(id)
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .frame(minHeight: 48)
        .stillMaterial(in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
    }

    // Era tint made light enough to read on the dark ground; white when the era has no tint.
    private func counterColor(_ model: NowPlayingScreenModel) -> Color {
        model.era.tint == nil ? .white.opacity(0.65) : SandwichPalette(model.era).accent
    }

    private func nameBlock(_ skin: LookSkin, model: NowPlayingScreenModel) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Spacer().frame(maxWidth: .infinity)
                Text(skin.title)
                    .font(.skin(skin, size: 36, weight: .bold, relativeTo: .largeTitle))
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Group {
                    if skin == .classic {
                        Color.clear.frame(height: 1)   // Classic has no number
                    } else {
                        Text("\(skin.number) of \(LookSkin.looks.count)")
                            .font(.system(size: 15).monospacedDigit())
                            .foregroundStyle(counterColor(model))
                            .accessibilityIdentifier("swapCounter")
                    }
                }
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
                            if skin.isBuilt, skin != LookStore.shared.skin {
                                applied = skin
                                LookStore.shared.setSkin(skin)
                            }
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
            .stillMaterial(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .padding(.horizontal, 12)
            .onChange(of: shown) { _, new in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(new, anchor: .center) }
            }
        }
    }
}
