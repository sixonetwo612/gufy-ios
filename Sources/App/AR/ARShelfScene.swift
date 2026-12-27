import ARKit
import Combine
import RealityKit
import UIKit

// The 3D side of the AR album shelf: builds the album entities, loads their pictures, handles
// taps and (without AR) drag-to-turn. ARShelfView owns one of these. Where each album sits comes
// from ShelfLayout (Sources/Core/ShelfLayout.swift).
@MainActor
final class ShelfScene: NSObject, ARSessionDelegate {
    let arView: ARView
    let useAR: Bool

    // One album on the shelf: its entities and which pictures it shows.
    private final class Item {
        var album: Album
        let slot: ShelfSlot
        let entity: Entity
        let cover: ModelEntity
        let title: Entity
        var pendant: Entity?
        var logo: Entity?
        var shown: [ShelfArt.Piece: String] = [:]
        var loading: [ShelfArt.Piece: String] = [:]
        var tasks: [ShelfArt.Piece: Task<Void, Never>] = [:]

        init(album: Album, slot: ShelfSlot, entity: Entity, cover: ModelEntity, title: Entity) {
            self.album = album
            self.slot = slot
            self.entity = entity
            self.cover = cover
            self.title = title
        }
    }

    private let spec = ShelfSpec()
    private var items: [String: Item] = [:]
    // Holds every album; the anchor places it in the room.
    private let shelfRoot = Entity()
    private var placement = ShelfPlacement()
    private var server: PlexServer?
    private let loadCovers: Bool
    // Hears when the owner's art arrives after the shelf is up.
    private var artWatch: AnyCancellable?
    // Takes over from this class once the shelf is placed (the session only holds it weakly).
    private lazy var trackingWatcher = ShelfTrackingWatcher(scene: self)

    private let onTracking: (Bool) -> Void
    private let onPick: (Album) -> Void

    init(useAR: Bool, albums: [Album], server: PlexServer?, loadCovers: Bool,
         onTracking: @escaping (Bool) -> Void, onPick: @escaping (Album) -> Void) {
        self.useAR = useAR
        self.server = server
        self.loadCovers = loadCovers
        self.onTracking = onTracking
        self.onPick = onPick
        arView = ARView(frame: .zero, cameraMode: useAR ? .ar : .nonAR, automaticallyConfigureSession: false)
        super.init()
        buildShelf(albums: albums)
        // Delivered a moment later, so the store already holds the new list when we read it.
        artWatch = ArtStore.shared.$manifest
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.loadMissingPictures() }
            }

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        arView.addGestureRecognizer(tap)

        if useAR {
            // The shelf is added once the first camera frame tells us where the phone points.
            arView.session.delegate = self
            let config = ARWorldTrackingConfiguration()
            config.worldAlignment = .gravity
            arView.session.run(config)
        } else {
            // No AR: dark room, camera at the origin, drag to turn the shelf.
            arView.environment.background = .color(UIColor(white: 0.04, alpha: 1))
            let cameraAnchor = AnchorEntity(world: SIMD3<Float>.zero)
            cameraAnchor.addChild(PerspectiveCamera())
            arView.scene.addAnchor(cameraAnchor)
            let shelfAnchor = AnchorEntity(world: SIMD3<Float>.zero)
            shelfAnchor.addChild(shelfRoot)
            arView.scene.addAnchor(shelfAnchor)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            arView.addGestureRecognizer(pan)
        }
    }

    func stop() {
        artWatch = nil
        for item in items.values {
            item.tasks.values.forEach { $0.cancel() }
            item.tasks = [:]
        }
        if useAR {
            arView.session.delegate = nil
            arView.session.pause()
        }
    }

    // The library or server changed while the shelf is open: fetch what is new or still missing.
    // Albums stay where they are.
    func update(albums: [Album], server: PlexServer?) {
        self.server = server
        for album in albums {
            items[album.id]?.album = album
        }
        loadMissingPictures()
    }

    // MARK: building the shelf

    private func buildShelf(albums: [Album]) {
        let slots = ShelfLayout.slots(count: albums.count, spec: spec)
        for slot in slots {
            let album = albums[slot.index]
            let parent = Entity()
            parent.name = ShelfLayout.entityName(albumID: album.id)
            parent.position = slot.position
            parent.orientation = simd_quatf(angle: slot.yaw, axis: [0, 1, 0])

            // Cover: a coloured square until the picture arrives.
            let cover = ModelEntity(mesh: .generatePlane(width: spec.itemWidth, height: spec.itemWidth),
                                    materials: [UnlitMaterial(color: Self.placeholderColor(album.title))])
            parent.addChild(cover)
            cover.generateCollisionShapes(recursive: false)

            // Name below: the title as 3D text, swapped for the owner's logo if there is one.
            let title = Self.titleText(album.title)
            title.position.y = -spec.itemWidth / 2 - 0.05
            parent.addChild(title)

            shelfRoot.addChild(parent)
            items[album.id] = Item(album: album, slot: slot, entity: parent, cover: cover, title: title)
        }
        loadMissingPictures()
    }

    private static func placeholderColor(_ title: String) -> UIColor {
        let hue = title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return UIColor(hue: CGFloat(hue) / 360, saturation: 0.35, brightness: 0.45, alpha: 1)
    }

    // The album name as flat white 3D text, centred on its own middle. The holder lets the
    // caller set the height while the text keeps its own centring offset.
    private static func titleText(_ text: String) -> Entity {
        let mesh = MeshResource.generateText(text, extrusionDepth: 0.002, font: .systemFont(ofSize: 0.03),
                                             containerFrame: CGRect(x: -0.13, y: -0.02, width: 0.26, height: 0.04),
                                             alignment: .center, lineBreakMode: .byTruncatingTail)
        let label = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .white)])
        let centre = mesh.bounds.center
        label.position = SIMD3<Float>(-centre.x, -centre.y, 0)
        label.generateCollisionShapes(recursive: false)
        let holder = Entity()
        holder.addChild(label)
        return holder
    }

    // MARK: pictures

    // Starts a fetch for every picture that is wanted and not shown yet. Safe to call again and again.
    private func loadMissingPictures() {
        for (id, item) in items {
            let entry = ArtStore.shared.album(album: item.album.title, artist: item.album.artist)
            let pendant = entry?.pendant
            let logo = ArtLogoView.asset(entry?.logo, videoAllowed: false)
            var wanted: [ShelfArt.Piece: String] = [:]
            if loadCovers, server != nil { wanted[.cover] = item.album.thumb }
            wanted[.pendant] = pendant?.sha256
            wanted[.logo] = logo?.sha256

            for piece in ShelfArt.toLoad(wanted: wanted, shown: item.shown, loading: item.loading) {
                guard let name = wanted[piece] else { continue }
                item.tasks[piece]?.cancel()
                item.loading[piece] = name
                let asset = piece == .pendant ? pendant : logo
                item.tasks[piece] = Task { @MainActor [weak self] in
                    await self?.load(piece, name: name, asset: asset, albumID: id)
                }
            }
        }
    }

    // Fetches one picture and puts it on its album. A failed fetch is tried again at the next change.
    private func load(_ piece: ShelfArt.Piece, name: String, asset: ArtAsset?, albumID: String) async {
        var image: UIImage?
        if piece == .cover {
            if let server = server { image = await CoverStore.shared.image(thumb: name, side: 512, server: server) }
        } else if let asset = asset {
            image = await Self.artImage(asset, store: ArtStore.shared)
        }
        guard !Task.isCancelled, let item = items[albumID], item.loading[piece] == name else { return }
        item.loading[piece] = nil
        guard let picture = image,
              let material = Self.material(for: picture, transparent: piece != .cover) else { return }
        item.shown[piece] = name
        show(picture, material: material, as: piece, on: item)
    }

    private func show(_ image: UIImage, material: UnlitMaterial, as piece: ShelfArt.Piece, on item: Item) {
        let side = spec.itemWidth
        switch piece {
        case .cover:
            item.cover.model?.materials = [material]
        case .pendant:
            let pendant = ModelEntity(mesh: .generatePlane(width: 0.09, height: 0.09), materials: [material])
            pendant.position.y = side / 2 + 0.06
            item.pendant?.removeFromParent()
            item.pendant = pendant
            item.entity.addChild(pendant)
            pendant.generateCollisionShapes(recursive: false)
        case .logo:
            // Fit inside 0.22 x 0.07 keeping the picture's shape.
            let aspect = Float(max(image.size.width, 1) / max(image.size.height, 1))
            var w: Float = 0.22
            var h = w / aspect
            if h > 0.07 { h = 0.07; w = h * aspect }
            let logo = ModelEntity(mesh: .generatePlane(width: w, height: h), materials: [material])
            logo.position.y = -side / 2 - 0.05
            item.title.removeFromParent()
            item.logo?.removeFromParent()
            item.logo = logo
            item.entity.addChild(logo)
            logo.generateCollisionShapes(recursive: false)
        }
    }

    // A still picture of one art asset (the poster for moving ones), decoded off the main thread.
    private static func artImage(_ asset: ArtAsset, store: ArtStore) async -> UIImage? {
        guard let file = await store.posterFile(for: asset) else { return nil }
        return await ArtImageLoader.load(file, maxPixels: 512)
    }

    private static func material(for image: UIImage, transparent: Bool) -> UnlitMaterial? {
        guard let cg = image.cgImage,
              let texture = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) else { return nil }
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        if transparent { material.blending = .transparent(opacity: 1.0) }
        return material
    }

    // MARK: touch

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard var entity = arView.entity(at: gesture.location(in: arView)) else { return }
        // Walk up from the cover, pendant or name to the album's own entity.
        while true {
            if let id = ShelfLayout.albumID(entityName: entity.name), let item = items[id] {
                pop(id)
                onPick(item.album)
                return
            }
            guard let parent = entity.parent else { return }
            entity = parent
        }
    }

    // The chosen cover steps toward you; the others go back to their slots.
    private func pop(_ id: String) {
        for (albumID, item) in items {
            var target = item.entity.transform
            target.translation = albumID == id ? ShelfLayout.popped(item.slot, by: 0.05, spec: spec) : item.slot.position
            item.entity.move(to: target, relativeTo: item.entity.parent, duration: 0.2, timingFunction: .easeInOut)
        }
    }

    // Without AR: dragging sideways turns the shelf about the up axis.
    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let dx = Float(gesture.translation(in: arView).x)
        gesture.setTranslation(.zero, in: arView)
        shelfRoot.orientation = simd_quatf(angle: -dx * 0.005, axis: [0, 1, 0]) * shelfRoot.orientation
    }

    // MARK: AR session

    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let transform = frame.camera.transform
        Task { @MainActor [weak self] in self?.place(at: transform) }
    }

    nonisolated func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        let normal: Bool
        if case .normal = camera.trackingState { normal = true } else { normal = false }
        Task { @MainActor [weak self] in self?.onTracking(normal) }
    }

    // Puts the shelf where the phone points, turned about the up axis only (stays level).
    private func place(at camera: simd_float4x4) {
        guard useAR, placement.frameArrived() else { return }
        // Placed: swap to a listener with no per-frame callback, so ARKit stops sending frames.
        if !placement.wantsFrames { arView.session.delegate = trackingWatcher }
        let back = camera.columns.2        // the camera looks along its own -z, so this points behind it
        let yaw = atan2(back.x, back.z)
        let position = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
        let matrix = Transform(scale: .one, rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]),
                               translation: position).matrix
        let anchor = AnchorEntity(world: matrix)
        anchor.addChild(shelfRoot)
        arView.scene.addAnchor(anchor)
    }
}

// Only passes on tracking changes. It has no frame callback on purpose.
private final class ShelfTrackingWatcher: NSObject, ARSessionDelegate {
    private weak var scene: ShelfScene?

    init(scene: ShelfScene) {
        self.scene = scene
    }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        scene?.session(session, cameraDidChangeTrackingState: camera)
    }
}
