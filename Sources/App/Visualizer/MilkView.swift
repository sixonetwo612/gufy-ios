import SwiftUI
import QuartzCore

// The full-screen Milk visualizer. Tap shows or hides the buttons; a swipe left or right changes the preset.
// The drawing is done by MilkModel and MilkRenderer; this file is only the screen around it.

// A plain view whose layer is a Metal layer.
final class MilkMetalView: UIView {
    var onSize: ((CGSize) -> Void)?

    override class var layerClass: AnyClass { CAMetalLayer.self }
    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Draw at most twice as many pixels as points: the picture is soft anyway.
        let scale = min(window?.screen.scale ?? UIScreen.main.scale, 2)
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: max(bounds.width * scale, 1), height: max(bounds.height * scale, 1))
        onSize?(bounds.size)
    }
}

private struct MilkLayerView: UIViewRepresentable {
    let model: MilkModel

    func makeUIView(context: Context) -> MilkMetalView {
        let view = MilkMetalView()
        view.isOpaque = true
        view.backgroundColor = .black
        model.attach(layer: view.metalLayer)
        view.onSize = { [weak model] size in model?.viewSizeChanged(size) }
        return view
    }

    func updateUIView(_ view: MilkMetalView, context: Context) {}
}

struct MilkView: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var equalizer: EqualizerModel
    @EnvironmentObject private var songInfo: SongInfoModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.stillLook) private var still
    @StateObject private var model = MilkModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            MilkLayerView(model: model)
                .fxMarker(.motion, active: scenePhase == .active && !still)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) { model.overlayShown.toggle() }
                }
                .gesture(
                    DragGesture(minimumDistance: 30).onEnded { drag in
                        let across = drag.translation.width
                        guard abs(across) > 60, abs(across) > abs(drag.translation.height) else { return }
                        model.step(across < 0 ? 1 : -1)
                    }
                )
                .accessibilityIdentifier("milkPicture")

            // The preset's name: always there for 2 s after a change, and while the buttons show.
            VStack {
                Spacer()
                Text(model.presetName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .shadow(radius: 6)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.35), in: Capsule())
                    .opacity(model.nameShown || model.overlayShown ? 1 : 0)
                    .animation(.easeInOut(duration: 0.4), value: model.nameShown)
                    .accessibilityIdentifier("milkName")
                    .padding(.bottom, model.overlayShown ? 90 : 60)
            }
            .allowsHitTesting(false)

            if model.overlayShown {
                VStack {
                    HStack {
                        Spacer()
                        Button(action: { dismiss() }) {
                            Image(systemName: "xmark")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.4), in: Circle())
                        }
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier("milkClose")
                    }
                    Spacer()
                    HStack {
                        arrowButton("chevron.left", label: "Previous look", id: "milkPrev", step: -1)
                        Spacer()
                        starButton
                        Spacer()
                        arrowButton("chevron.right", label: "Next look", id: "milkNext", step: 1)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .transition(.opacity)
            }
        }
        .statusBarHidden(true)
        .onAppear { model.appear(player: player, equalizer: equalizer) }
        .onDisappear { model.disappear() }
        .onChange(of: scenePhase) { _, phase in model.setForeground(phase == .active) }
        .task(id: player.currentTrack?.key ?? "") {
            await model.coverChanged(track: player.currentTrack, app: app)
        }
        // The song's map, for "Change look on the drop": once per song.
        .task(id: player.currentTrack?.key ?? "") {
            await model.mapChanged(song: player.currentSong, info: songInfo)
        }
    }

    // The star: keeps the showing look as a favourite (Settings can shuffle only the favourites).
    private var starButton: some View {
        Button(action: { model.toggleFavourite() }) {
            Image(systemName: model.isFavourite ? "star.fill" : "star")
                .font(.title3.weight(.semibold))
                .foregroundStyle(model.isFavourite ? Color.yellow : Color.white)
                .frame(width: 52, height: 52)
                .background(.black.opacity(0.4), in: Circle())
        }
        .accessibilityLabel("Favourite look")
        .accessibilityValue(model.isFavourite ? "starred" : "not starred")
        .accessibilityIdentifier("milkStar")
    }

    private func arrowButton(_ symbol: String, label: String, id: String, step: Int) -> some View {
        Button(action: { model.step(step) }) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(.black.opacity(0.4), in: Circle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}
