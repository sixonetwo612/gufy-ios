import Foundation
import simd

// AR album shelf (PLAN-ar-shelf.md): where each album sits in the room, kept free of
// RealityKit so it can be unit tested.
//
// Space: metres, relative to the viewer at the moment the shelf is placed
// (gravity-aligned, yaw only). +x right, +y up, -z straight ahead.
// The shelf is a curved wall: every item sits on a circle of `radius` around the viewer
// and faces back at them. Rules that must always hold:
// - every slot is exactly `radius` from the viewer in the x-z plane;
// - neighbours in a row never overlap (centre-to-centre distance > itemWidth);
// - a row is centred straight ahead (slot angles symmetric about 0);
// - rows fill top first, `perRow` per row, the last row may be short and is centred too;
// - never more than perRow * maxRows slots; zero or negative count gives none.

struct ShelfSlot: Equatable {
    let index: Int              // position in the input order
    let row: Int                // 0 = top row
    let column: Int             // 0 = leftmost in its row
    let position: SIMD3<Float>  // centre of the cover
    let yaw: Float              // radians about +y; a plane facing +z turned by this faces the viewer
}

struct ShelfSpec: Equatable {
    var radius: Float = 1.2     // distance from the viewer
    var itemWidth: Float = 0.26 // cover side
    var gap: Float = 0.06       // arc length between covers
    var rowHeight: Float = 0.48 // cover + pendant above + logo below, with clearance between rows
    var perRow: Int = 6
    var maxRows: Int = 3
    var topY: Float = 0.2       // top row centre, above the viewer's eye level

    var maxItems: Int { max(0, perRow) * max(0, maxRows) }
    /// Angle between neighbouring covers: arc length (itemWidth + gap) over the radius.
    var step: Float { radius > 0 ? (itemWidth + gap) / radius : 0 }
}

enum ShelfLayout {
    static let entityPrefix = "shelf-album-"

    /// Slots for `count` items. See the rules at the top of this file.
    static func slots(count: Int, spec: ShelfSpec = ShelfSpec()) -> [ShelfSlot] {
        let n = min(max(count, 0), spec.maxItems)
        guard n > 0, spec.perRow > 0 else { return [] }
        var out: [ShelfSlot] = []
        out.reserveCapacity(n)
        for index in 0..<n {
            let row = index / spec.perRow
            let column = index % spec.perRow
            let inRow = min(spec.perRow, n - row * spec.perRow)
            let theta = (Float(column) - Float(inRow - 1) / 2) * spec.step
            let position = SIMD3<Float>(spec.radius * sin(theta),
                                        spec.topY - Float(row) * spec.rowHeight,
                                        -spec.radius * cos(theta))
            out.append(ShelfSlot(index: index, row: row, column: column, position: position, yaw: -theta))
        }
        return out
    }

    /// The tapped cover moves `by` metres toward the viewer along its own line of sight.
    static func popped(_ slot: ShelfSlot, by distance: Float, spec: ShelfSpec = ShelfSpec()) -> SIMD3<Float> {
        guard spec.radius > 0 else { return slot.position }
        let scale = max(spec.radius - distance, 0) / spec.radius
        return SIMD3<Float>(slot.position.x * scale, slot.position.y, slot.position.z * scale)
    }

    /// Which albums go on the shelf: newest added first, ties by title (case-insensitive) then id,
    /// at most `limit`.
    static func albums(_ all: [Album], limit: Int = ShelfSpec().maxItems) -> [Album] {
        let sorted = all.sorted { a, b in
            if a.addedAt != b.addedAt { return a.addedAt > b.addedAt }
            let ta = a.title.lowercased(), tb = b.title.lowercased()
            if ta != tb { return ta < tb }
            return a.id < b.id
        }
        return Array(sorted.prefix(max(limit, 0)))
    }

    /// Name of the RealityKit entity for an album (the tap hit test reads it back).
    static func entityName(albumID: String) -> String { entityPrefix + albumID }

    /// The album id from an entity name, or nil when the entity is not a shelf album.
    static func albumID(entityName: String) -> String? {
        guard entityName.hasPrefix(entityPrefix) else { return nil }
        let id = String(entityName.dropFirst(entityPrefix.count))
        return id.isEmpty ? nil : id
    }
}

// Whether the shelf still has to be put down in the room. While it does, the AR view listens to every camera
// frame; once placed it stops.
struct ShelfPlacement: Equatable {
    private(set) var placed = false

    var wantsFrames: Bool { !placed }

    // A camera frame came in. True only for the first one: put the shelf down now.
    mutating func frameArrived() -> Bool {
        guard !placed else { return false }
        placed = true
        return true
    }
}

// Which pictures of one album on the shelf have to be fetched.
enum ShelfArt {
    enum Piece: CaseIterable {
        case cover, pendant, logo
    }

    // Each dictionary holds a picture's name (cover address or art file hash) per piece. A piece is fetched
    // when there is one to show that is neither on the shelf nor already being fetched.
    static func toLoad(wanted: [Piece: String], shown: [Piece: String], loading: [Piece: String]) -> [Piece] {
        return Piece.allCases.filter { piece in
            guard let name = wanted[piece] else { return false }
            return shown[piece] != name && loading[piece] != name
        }
    }
}
