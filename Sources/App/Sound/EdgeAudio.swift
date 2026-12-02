import Foundation
import Synchronization

// The hand-over between the audio thread (EqualizerTap) and the edge visualizer on screen.
// Everything the audio thread touches is an atomic number, so it never waits for the main thread:
//  - edgeMeterWanted: set by the screen while the line is visible; the audio thread measures only then.
//  - edgeLevelsWord: the 8 band levels, a byte each, in one 64-bit number (see EdgeLevelsPacking).
//  - edgeLevelsTick: goes up by one every time new levels are published, so the screen can tell when
//    no levels are arriving (for example over AirPlay) and let the line rest.
let edgeMeterWanted = Atomic<Bool>(false)
let edgeLevelsWord = Atomic<UInt64>(0)
let edgeLevelsTick = Atomic<UInt32>(0)

@MainActor
enum EdgeAudio {
    // Every edge line that is on screen right now. The meter runs while at least one is.
    private static var visible = Set<UUID>()

    static func setVisible(_ id: UUID, _ on: Bool) {
        if on { visible.insert(id) } else { visible.remove(id) }
        edgeMeterWanted.store(!visible.isEmpty, ordering: .relaxed)
        if visible.isEmpty { edgeLevelsWord.store(0, ordering: .relaxed) }
    }

    // The latest levels and the publish counter.
    static func latest() -> (levels: [Float], tick: UInt32) {
        (EdgeLevelsPacking.unpack(edgeLevelsWord.load(ordering: .relaxed)), edgeLevelsTick.load(ordering: .relaxed))
    }
}
