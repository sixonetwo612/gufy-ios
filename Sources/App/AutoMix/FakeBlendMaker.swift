import Foundation

// The demo's blend maker (-FakePlex with -FakeAutoMix): no server, no hashing.
// It makes a 4 second soft tone at once and cuts the outgoing song 4 seconds before its end,
// so the UI test can see the whole path (pill, splice, change of song) on the simulator.
struct FakeBlendMaker: BlendMaker {
    // Nothing to warm: there is no server.
    func warm(_ songs: [BlendSong]) async {}

    func make(out: BlendSong, in incoming: BlendSong, position: Double, options: AutoMixOptions) async throws -> MadeBlend {
        let rate = 44100
        let seconds = 4.0
        let frames = Int(seconds * Double(rate))

        // Raw audio the way the server sends it: stereo, 32-bit float, no header.
        var samples = [Float](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            let value = Float(0.15 * sin(2 * Double.pi * 330 * Double(i) / Double(rate)))
            samples[2 * i] = value
            samples[2 * i + 1] = value
        }
        let pcm = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        let wav = BlendWAV.make(pcm: pcm, rate: rate, fromFrame: 0, toFrame: frames)
        let file = try BlendFiles.write(wav)

        // The blend starts 4 seconds before the end of the outgoing song and joins the
        // incoming song 2 seconds in.
        let splice = BlendSplice(outgoingEnd: max(1, out.duration - seconds), fromFrame: 0, toFrame: frames,
                                 incomingFrom: 2.0, rate: rate)
        return MadeBlend(splice: splice, file: file)
    }
}
