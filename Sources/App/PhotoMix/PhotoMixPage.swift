import AVFoundation
import PhotosUI
import SwiftUI

// "Soundtrack this": a photo in, a mix from the library out. The photo is the control: it fills the top of the
// page, and touching a spot reads the mix again from there.
struct PhotoMixPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var suggestLess = SuggestLessStore.shared
    @ObservedObject private var traits = TraitsStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var mix = PhotoMixModel()
    @State private var picked: PhotosPickerItem?
    @State private var showCamera = false
    @State private var cameraDenied = false
    @State private var saving = false

    private let demo = ProcessInfo.processInfo.arguments.contains("-FakePhoto")

    var body: some View {
        GeometryReader { screen in
            if let read = mix.read {
                results(read, width: screen.size.width, height: screen.size.height, top: screen.safeAreaInsets.top)
            } else {
                start
            }
        }
        .velvetPlayerWash()
        .dynamicTypeSize(...SkinTextScale.limit)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            mix.open {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
                return await Task.detached { UIImage(data: data) }.value
            }
        }
        // Pick again for a new photo or spot, and when the library or the held back songs change.
        .onChange(of: mix.read?.picture) { _, _ in pick() }
        .onChange(of: mix.spot) { _, _ in pick() }
        .onChange(of: model.index.tracks.count) { _, _ in pick() }
        .onChange(of: suggestLess.version) { _, _ in pick() }
        .onChange(of: traits.byFile.count) { _, _ in pick() }
        .fullScreenCover(isPresented: $showCamera) {
            PhotoCamera { image in
                showCamera = false
                if let image { mix.open { image } }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $saving) {
            SaveQueueSheet(tracks: mix.result?.tracks ?? [])
                .environmentObject(model)
        }
    }

    private func pick() {
        mix.pick(tracks: model.index.tracks, held: suggestLess.list, traits: traits.snapshot)
    }

    // MARK: before a photo

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VelvetBackPill()
                Text("Soundtrack this")
                    .font(Velvet.Font.pageTitle)
                    .foregroundColor(Velvet.Color.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Take or choose a photo and get songs from your library that fit it. The photo stays on your phone and is not saved.")
                    .font(Velvet.Font.medium(15, relativeTo: .subheadline))
                    .foregroundColor(Velvet.Color.muted)
                if mix.reading {
                    ProgressView("Looking at the photo")
                        .foregroundColor(Velvet.Color.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                } else {
                    choices.padding(.top, 12)
                }
                if mix.failed {
                    note("That photo could not be opened. Try another one.")
                }
                if cameraDenied {
                    note("Gufy may not use the camera. You can allow it in Settings.")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(VelvetPillStyle(filled: false))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
    }

    private var choices: some View {
        let camera = UIImagePickerController.isSourceTypeAvailable(.camera)
        return VStack(spacing: 10) {
            if camera {
                Button(action: takePhoto) {
                    Label("Take a photo", systemImage: "camera").frame(maxWidth: .infinity)
                }
                .buttonStyle(VelvetPillStyle(filled: true))
                .accessibilityIdentifier("photoMixTake")
            }
            PhotosPicker(selection: $picked, matching: .images) {
                Label("Choose a photo", systemImage: "photo").frame(maxWidth: .infinity)
            }
            .buttonStyle(VelvetPillStyle(filled: !camera))
            .accessibilityIdentifier("photoMixChoose")
            if demo {
                Button(action: { mix.open { PhotoSound.demoPicture() } }) {
                    Text("Demo photo").frame(maxWidth: .infinity)
                }
                .buttonStyle(VelvetPillStyle(filled: false))
                .accessibilityIdentifier("photoMixDemo")
            }
        }
    }

    private func takePhoto() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showCamera = true
        case .notDetermined:
            Task { @MainActor in
                if await AVCaptureDevice.requestAccess(for: .video) { showCamera = true } else { cameraDenied = true }
            }
        default:
            cameraDenied = true
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Velvet.Font.medium(15, relativeTo: .subheadline))
            .foregroundColor(Velvet.Color.text)
    }

    // MARK: after a photo

    private func results(_ read: PhotoRead, width: CGFloat, height: CGFloat, top: CGFloat) -> some View {
        // The photo's own shape, but never more than a bit over half the screen and never a thin strip.
        let natural = width * read.picture.size.height / max(1, read.picture.size.width)
        let photoHeight = max(min(natural, (height + top) * 0.55), 220)
        return ScrollView {
            VStack(spacing: 20) {
                photo(read, size: CGSize(width: width, height: photoHeight), top: top)
                if let result = mix.result {
                    songs(result)
                } else {
                    ProgressView()
                }
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
    }

    private func photo(_ read: PhotoRead, size: CGSize, top: CGFloat) -> some View {
        let image = read.picture.size
        return ZStack(alignment: .topLeading) {
            Image(uiImage: read.picture)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .mask(
                    LinearGradient(stops: [.init(color: .black, location: 0),
                                           .init(color: .black, location: 0.7),
                                           .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .allowsHitTesting(false)
            if let spot = mix.spot {
                ring(at: PhotoCrop.point(spot, view: size, image: image))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { tap in
            touch(PhotoCrop.unit(tap.location, view: size, image: image))
        })
        // A sideways drag moves the ring; up and down still scrolls the page.
        .simultaneousGesture(DragGesture(minimumDistance: 16).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            touch(PhotoCrop.unit(drag.location, view: size, image: image))
        })
        .accessibilityElement()
        .accessibilityLabel("Your photo")
        .accessibilityValue(mix.spot == nil ? "Reading the whole photo" : "Reading one spot")
        .accessibilityHint("Touch a spot to pick songs from that part")
        .accessibilityAddTraits(.isImage)
        .accessibilityAction(named: "Read the left side") { touch(CGPoint(x: 0.2, y: 0.5)) }
        .accessibilityAction(named: "Read the right side") { touch(CGPoint(x: 0.8, y: 0.5)) }
        .accessibilityAction(named: "Read the top") { touch(CGPoint(x: 0.5, y: 0.2)) }
        .accessibilityAction(named: "Read the bottom") { touch(CGPoint(x: 0.5, y: 0.8)) }
        .accessibilityAction(named: "Read the whole photo") { touch(nil) }
        .accessibilityIdentifier("photoMixPhoto")
        // Keeps the clock and the Back button readable over a bright photo.
        .overlay(alignment: .top) {
            LinearGradient(colors: [Color.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: top + 24)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            VelvetBackPill()
                .background(Capsule().fill(Velvet.Color.groundTop.opacity(0.85)))
                .padding(.leading, 20)
                .padding(.top, top + 4)
        }
    }

    private func ring(at point: CGPoint) -> some View {
        Circle()
            .stroke(Color.white, lineWidth: 3)
            .background(Circle().stroke(Color.black.opacity(0.6), lineWidth: 6))
            .frame(width: 72, height: 72)
            .position(point)
            .allowsHitTesting(false)
    }

    private func touch(_ unit: CGPoint?) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { mix.touch(unit) }
    }

    @ViewBuilder
    private func songs(_ result: PhotoMixModel.Result) -> some View {
        VStack(spacing: 12) {
            Text(result.line)
                .font(Velvet.Font.shelfTitle)
                .foregroundColor(Velvet.Color.text)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("photoMixLine")
            if mix.spot != nil {
                textButton("Whole photo", id: "photoMixWhole") { touch(nil) }
            }
            if result.tracks.count < PhotoMix.minimum {
                emptyState
                textButton("Another photo", id: "photoMixAnother") { mix.clear() }
            } else {
                actions(result.tracks)
            }
        }
        .padding(.horizontal, 20)

        if result.tracks.count >= PhotoMix.minimum {
            LazyVStack(spacing: 4) {
                ForEach(Array(result.tracks.indices), id: \.self) { index in
                    CardTrackRow(queue: result.tracks, index: index, showNumber: true, numberByPosition: true)
                        .accessibilityIdentifier("photoMixSong\(index)")
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var emptyState: some View {
        note(model.index.tracks.isEmpty
             ? "Your library is still loading."
             : "The Gufy server has not measured enough of your songs yet. Try again later.")
            .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private func actions(_ tracks: [Track]) -> some View {
        Text("\(tracks.count) songs")
            .font(Velvet.Font.medium(13, relativeTo: .footnote))
            .foregroundColor(Velvet.Color.muted)
        HStack(spacing: 10) {
            Button(action: { player.play(tracks: tracks, from: 0, shuffle: false) }) {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(VelvetPillStyle(filled: true))
            .accessibilityIdentifier("photoMixPlay")
            Button(action: { player.playShuffled(tracks: tracks) }) {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(VelvetPillStyle(filled: false))
            .accessibilityIdentifier("photoMixShuffle")
        }
        // Side by side, or one under the other when the text is large.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) { more }
            VStack(spacing: 0) { more }
        }
    }

    @ViewBuilder
    private var more: some View {
        textButton("Save as playlist", id: "photoMixSave") { saving = true }
        textButton("Another photo", id: "photoMixAnother") { mix.clear() }
    }

    private func textButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Velvet.Font.semibold(15, relativeTo: .subheadline))
                .foregroundColor(Velvet.Color.text)
                .underline()
                .lineLimit(1)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
