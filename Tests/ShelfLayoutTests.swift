import XCTest
import simd
@testable import GufyPlayer

/// Where the AR shelf puts each album (PLAN-ar-shelf.md).
final class ShelfLayoutTests: XCTestCase {

    private func album(_ id: String, _ title: String, added: Int) -> Album {
        Album(id: id, title: title, artist: "A", year: nil, thumb: nil, addedAt: added, tracks: [])
    }

    // 1
    func testOneAlbumStraightAhead() {
        let slots = ShelfLayout.slots(count: 1)
        XCTAssertEqual(slots.count, 1)
        let s = slots[0]
        XCTAssertEqual(s.position.x, 0, accuracy: 0.0005)
        XCTAssertEqual(s.position.y, 0.2, accuracy: 0.0005)
        XCTAssertEqual(s.position.z, -1.2, accuracy: 0.0005)
        XCTAssertEqual(s.yaw, 0, accuracy: 0.0005)
        XCTAssertEqual(s.row, 0)
        XCTAssertEqual(s.column, 0)
        XCTAssertEqual(s.index, 0)
    }

    // 2
    func testTwoAlbumsSymmetric() {
        let slots = ShelfLayout.slots(count: 2)
        XCTAssertEqual(slots.count, 2)
        let a = slots[0], b = slots[1]
        XCTAssertEqual(a.position.x, -0.159526, accuracy: 0.0005)
        XCTAssertEqual(a.position.z, -1.189349, accuracy: 0.0005)
        XCTAssertEqual(a.yaw, 0.133333, accuracy: 0.0005)
        XCTAssertEqual(b.position.x, 0.159526, accuracy: 0.0005)
        XCTAssertEqual(b.position.z, -1.189349, accuracy: 0.0005)
        XCTAssertEqual(b.yaw, -0.133333, accuracy: 0.0005)
        XCTAssertEqual(a.position.y, 0.2, accuracy: 0.0005)
        XCTAssertEqual(b.position.y, 0.2, accuracy: 0.0005)
    }

    // 3
    func testFullRowOfSix() {
        let slots = ShelfLayout.slots(count: 6)
        XCTAssertEqual(slots.count, 6)
        let xs: [Float] = [-0.742044, -0.467302, -0.159526, 0.159526, 0.467302, 0.742044]
        let zs: [Float] = [-0.943065, -1.105273, -1.189349, -1.189349, -1.105273, -0.943065]
        let yaws: [Float] = [0.666667, 0.4, 0.133333, -0.133333, -0.4, -0.666667]
        for (i, s) in slots.enumerated() {
            XCTAssertEqual(s.position.x, xs[i], accuracy: 0.0005)
            XCTAssertEqual(s.position.z, zs[i], accuracy: 0.0005)
            XCTAssertEqual(s.yaw, yaws[i], accuracy: 0.0005)
            XCTAssertEqual(s.row, 0)
            XCTAssertEqual(s.column, i)
        }
    }

    // 4
    func testSeventhAlbumStartsCentredSecondRow() {
        let slots = ShelfLayout.slots(count: 7)
        XCTAssertEqual(slots.count, 7)
        let s = slots[6]
        XCTAssertEqual(s.row, 1)
        XCTAssertEqual(s.column, 0)
        XCTAssertEqual(s.position.x, 0, accuracy: 0.0005)
        XCTAssertEqual(s.position.y, -0.28, accuracy: 0.0005)
        XCTAssertEqual(s.position.z, -1.2, accuracy: 0.0005)
        XCTAssertEqual(s.yaw, 0, accuracy: 0.0005)
    }

    // 5
    func testCapsAtEighteen() {
        let slots = ShelfLayout.slots(count: 100)
        XCTAssertEqual(slots.count, 18)
        XCTAssertEqual(ShelfSpec().maxItems, 18)
        let last = slots[17]
        XCTAssertEqual(last.row, 2)
        XCTAssertEqual(last.position.y, -0.76, accuracy: 0.0005)
    }

    // 6
    func testZeroAndNegativeGiveNothing() {
        XCTAssertTrue(ShelfLayout.slots(count: 0).isEmpty)
        XCTAssertTrue(ShelfLayout.slots(count: -3).isEmpty)
    }

    // 7
    func testEverySlotOnTheCircle() {
        for count in 1...18 {
            let slots = ShelfLayout.slots(count: count)
            for s in slots {
                let r = (s.position.x * s.position.x + s.position.z * s.position.z).squareRoot()
                XCTAssertEqual(r, 1.2, accuracy: 0.0005)
                XCTAssertLessThan(s.position.z, 0)
            }
        }
    }

    // 8
    func testNeighboursNeverOverlap() {
        for count in 1...18 {
            let slots = ShelfLayout.slots(count: count)
            for i in 0..<(slots.count - 1) {
                let a = slots[i], b = slots[i + 1]
                guard a.row == b.row, b.column == a.column + 1 else { continue }
                XCTAssertGreaterThan(simd_distance(a.position, b.position), 0.26)
            }
        }
        let two = ShelfLayout.slots(count: 2)
        XCTAssertEqual(simd_distance(two[0].position, two[1].position), 0.319053, accuracy: 0.0005)
    }

    // 9
    func testRowsCentred() {
        for count in 1...18 {
            let slots = ShelfLayout.slots(count: count)
            let rows = Dictionary(grouping: slots, by: { $0.row })
            for (_, group) in rows {
                let sumYaw = group.reduce(Float(0)) { $0 + $1.yaw }
                XCTAssertEqual(sumYaw, 0, accuracy: 0.0005)
            }
        }
    }

    // 10
    func testCustomSpec() {
        let spec = ShelfSpec(radius: 2, itemWidth: 0.3, gap: 0.1, rowHeight: 0.5, perRow: 2, maxRows: 2, topY: 0)
        let slots = ShelfLayout.slots(count: 3, spec: spec)
        XCTAssertEqual(slots.count, 3)
        let first = slots[0]
        XCTAssertEqual(first.position.x, -0.199667, accuracy: 0.0005)
        XCTAssertEqual(first.position.z, -1.990008, accuracy: 0.0005)
        let third = slots[2]
        XCTAssertEqual(third.row, 1)
        XCTAssertEqual(third.position.x, 0, accuracy: 0.0005)
        XCTAssertEqual(third.position.y, -0.5, accuracy: 0.0005)
        XCTAssertEqual(third.position.z, -2, accuracy: 0.0005)
    }

    // 11
    func testPoppedMovesTowardViewer() {
        let s = ShelfLayout.slots(count: 6)[0]
        let p = ShelfLayout.popped(s, by: 0.05)
        XCTAssertEqual(p.x, -0.711125, accuracy: 0.0005)
        XCTAssertEqual(p.y, 0.2, accuracy: 0.0005)
        XCTAssertEqual(p.z, -0.90377, accuracy: 0.0005)
    }

    // 12
    func testAlbumsNewestFirst() {
        let input = [
            album("a", "Zed", added: 1),
            album("b", "beta", added: 5),
            album("c", "Alpha", added: 5),
            album("d", "x", added: 3),
        ]
        XCTAssertEqual(ShelfLayout.albums(input).map(\.id), ["c", "b", "d", "a"])
        XCTAssertEqual(ShelfLayout.albums(input, limit: 2).map(\.id), ["c", "b"])
        XCTAssertEqual(ShelfLayout.albums(input, limit: 0).map(\.id), [])
    }

    // 13
    func testAlbumsTieOnTitleUsesID() {
        let input = [album("z", "Same", added: 1), album("m", "same", added: 1)]
        XCTAssertEqual(ShelfLayout.albums(input).map(\.id), ["m", "z"])
    }

    // 14
    func testAlbumsCappedAtEighteen() {
        let input = (0..<30).map { album("\($0)", "A\($0)", added: $0) }
        let out = ShelfLayout.albums(input)
        XCTAssertEqual(out.count, 18)
        XCTAssertEqual(out.first?.id, "29")
    }

    // 15
    func testEntityNameRoundTrip() {
        XCTAssertEqual(ShelfLayout.entityName(albumID: "42"), "shelf-album-42")
        XCTAssertEqual(ShelfLayout.albumID(entityName: "shelf-album-42"), "42")
        XCTAssertNil(ShelfLayout.albumID(entityName: "shelf-album-"))
        XCTAssertNil(ShelfLayout.albumID(entityName: "cover"))
        XCTAssertNil(ShelfLayout.albumID(entityName: "x-shelf-album-1"))
    }
}