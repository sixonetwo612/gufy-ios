import Foundation
import Synchronization

// The hand-over between the audio thread (the meter stage in EqualizerTap) and the full-screen Milk view.
// Like EdgeAudio, everything the audio thread touches is an atomic number or a pointer made in advance,
// so it never waits for the main thread, never allocates and never takes a lock:
//  - milkMeterWanted: set while a Milk view is on screen; the audio thread then publishes the extras below.
//  - the three energies (low, mid, treble: summed linear amplitudes, a Float's bits each).
//  - the last 512 samples of each side, in two fixed buffers. A frame read while the audio thread writes
//    can be torn between two moments; that cannot be seen in a wave.
//  - milkTick: goes up by one at every publish, so the view can tell when nothing arrives (AirPlay, pause).
// The 8 band levels come the same way as for the edge line (edgeLevelsWord): the meter fills them in
// whenever either the edge line or Milk wants the meter.
let milkMeterWanted = Atomic<Bool>(false)
let milkEnergyLow = Atomic<UInt32>(0)
let milkEnergyMid = Atomic<UInt32>(0)
let milkEnergyHigh = Atomic<UInt32>(0)
let milkTick = Atomic<UInt32>(0)

// The two wave buffers. Made once on the main thread (MilkAudio.setVisible touches `shared` first), then
// only read and written through the pointers.
final class MilkWaveStore: @unchecked Sendable {
    static let length = MilkInput.waveLength
    static let shared = MilkWaveStore()
    let left: UnsafeMutablePointer<Float>
    let right: UnsafeMutablePointer<Float>

    private init() {
        left = UnsafeMutablePointer<Float>.allocate(capacity: Self.length)
        left.initialize(repeating: 0, count: Self.length)
        right = UnsafeMutablePointer<Float>.allocate(capacity: Self.length)
        right.initialize(repeating: 0, count: Self.length)
    }
}

// Audio thread: publishes the three energies of the window that just finished.
func milkPublishEnergies(_ energies: SIMD3<Float>) {
    milkEnergyLow.store(energies.x.bitPattern, ordering: .relaxed)
    milkEnergyMid.store(energies.y.bitPattern, ordering: .relaxed)
    milkEnergyHigh.store(energies.z.bitPattern, ordering: .relaxed)
    milkTick.wrappingAdd(1, ordering: .relaxed)
}

// Audio thread: keeps the last 512 frames of each side. A buffer shorter than that pushes the older
// samples down; a longer one just replaces them. `right` may be the same pointer as `left` (mono).
func milkPublishWave(left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int) {
    let length = MilkWaveStore.length
    if frames <= 0 { return }
    let store = MilkWaveStore.shared
    if frames >= length {
        store.left.update(from: left + (frames - length), count: length)
        store.right.update(from: right + (frames - length), count: length)
    } else {
        let keep = length - frames
        memmove(store.left, store.left + frames, keep * MemoryLayout<Float>.size)
        memmove(store.right, store.right + frames, keep * MemoryLayout<Float>.size)
        (store.left + keep).update(from: left, count: frames)
        (store.right + keep).update(from: right, count: frames)
    }
}

@MainActor
enum MilkAudio {
    // Every Milk view that is on screen right now. The extras are published while at least one is.
    private static var visible = Set<UUID>()

    static func setVisible(_ id: UUID, _ on: Bool) {
        if on {
            _ = MilkWaveStore.shared          // make the buffers here, never on the audio thread
            visible.insert(id)
        } else {
            visible.remove(id)
        }
        milkMeterWanted.store(!visible.isEmpty, ordering: .relaxed)
    }

    // The latest energies and the publish counter.
    static func latest() -> (energies: SIMD3<Float>, tick: UInt32) {
        let energies = SIMD3<Float>(Float(bitPattern: milkEnergyLow.load(ordering: .relaxed)),
                                    Float(bitPattern: milkEnergyMid.load(ordering: .relaxed)),
                                    Float(bitPattern: milkEnergyHigh.load(ordering: .relaxed)))
        return (energies, milkTick.load(ordering: .relaxed))
    }

    // Copies the latest wave into the input's two arrays (no new arrays are made when they are already the right size).
    static func readWave(into input: inout MilkInput) {
        let n = MilkWaveStore.length
        if input.left.count != n { input.left = [Float](repeating: 0, count: n) }
        if input.right.count != n { input.right = [Float](repeating: 0, count: n) }
        let store = MilkWaveStore.shared
        input.left.withUnsafeMutableBufferPointer { $0.baseAddress?.update(from: store.left, count: n) }
        input.right.withUnsafeMutableBufferPointer { $0.baseAddress?.update(from: store.right, count: n) }
    }
}
