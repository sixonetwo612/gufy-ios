import XCTest
@testable import GufyPlayer

// The Settings choice for the full-screen visualizer, the two cover looks, and the favourites rules as the screen uses them.
final class MilkLooksTests: XCTestCase {
    private let names = ["a", "b", "c", "d"]

    func testChoiceFromSavedValue() {
        XCTAssertEqual(MilkChoice.from(saved: "shuffle", names: names), .shuffle)
        XCTAssertEqual(MilkChoice.from(saved: "favourites", names: names), .shuffleFavourites)
        XCTAssertEqual(MilkChoice.from(saved: "c", names: names), .fixed(2))
        XCTAssertEqual(MilkChoice.from(saved: "gone", names: names), .shuffle)
    }

    func testOnlyFixedLooksStopShuffling() {
        XCTAssertTrue(MilkChoice.shuffle.isShuffling)
        XCTAssertTrue(MilkChoice.shuffleFavourites.isShuffling)
        XCTAssertFalse(MilkChoice.fixed(1).isShuffling)
        XCTAssertEqual(MilkChoice.fixed(1).fixedIndex, 1)
        XCTAssertNil(MilkChoice.shuffle.fixedIndex)
    }

    func testCoverLooksAreAtTheEndOfTheList() {
        let list = MilkEngine.presets.map(\.name)
        XCTAssertEqual(Array(list.suffix(2)), ["Cover Pulse", "Cover Kaleido"])
    }

    private func engine(_ index: Int, hasCover: Bool) -> MilkEngine {
        let e = MilkEngine(selected: index, aspect: 9.0 / 16.0, size: (width: 360, height: 640))
        e.hasCover = hasCover
        return e
    }

    private func run(_ e: MilkEngine) {
        var input = MilkInput()
        input.energies = SIMD3<Float>(0.3, 0.1, 0.05)
        let colours = [UInt8](repeating: 200, count: MilkPalette.loopSteps * 4)
        for _ in 0..<5 { e.step(dt: 1.0 / 60.0, input: input, colours: colours, feel: MilkFeel()) }
    }

    func testCoverLooksDrawTheCoverOnlyWhenThereIsOne() {
        for index in [70, 71] {
            let with = engine(index, hasCover: true)
            run(with)
            XCTAssertEqual(with.draw.cover.count, 6, "one square of two triangles")
            XCTAssertTrue(with.draw.cover.allSatisfy { $0.pos.x.isFinite && $0.pos.y.isFinite })
            let without = engine(index, hasCover: false)
            run(without)
            XCTAssertTrue(without.draw.cover.isEmpty, "no cover: the colour loop's look")
            XCTAssertFalse(without.draw.additive.isEmpty && without.draw.blended.isEmpty, "the fallback draws something")
        }
    }

    func testCoverSquareStaysSquareOnScreen() {
        let e = engine(70, hasCover: true)
        run(e)
        let v = e.draw.cover
        // Picture space: clip x times the aspect, clip y. Corners 0 and 1 are the top edge, 0 and 2 the left edge.
        let width = (v[1].pos.x - v[0].pos.x) * e.aspect
        let height = v[0].pos.y - v[2].pos.y
        XCTAssertEqual(width, height, accuracy: 0.001)
        XCTAssertEqual(v[0].uv, SIMD2<Float>(0, 0))
        XCTAssertEqual(v[4].uv, SIMD2<Float>(1, 0))
        XCTAssertEqual(v[5].uv, SIMD2<Float>(1, 1))
    }

    func testStarringAndShufflePoolAsTheScreenUsesThem() {
        var stars: [String] = []
        stars = MilkFavourites.toggled(stars, name: "d")
        stars = MilkFavourites.toggled(stars, name: "b")
        XCTAssertEqual(MilkFavourites.shufflePool(names: names, favourites: stars, favouritesOnly: true), [1, 3])
        var shuffle = MilkShuffle(seed: 7)
        for _ in 0..<20 {
            XCTAssertEqual(shuffle.pick(from: [1, 3], except: 1), 3)
        }
    }

    func testSettingsSearchFindsTheNewRows() {
        let drop = SettingsIndex.search("drop")
        XCTAssertTrue(drop.contains(where: { $0.id == "viz.changeOnDrop" && $0.section == "Full-screen visualizer" }))
        XCTAssertTrue(SettingsIndex.search("favourites").contains(where: { $0.id == "viz.preset" }))
    }
}
