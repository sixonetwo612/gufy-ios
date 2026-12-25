import Foundation

// The band around your head (PLAN-band-around-head.md): the math that places voice, drums, bass and other
// around the listener inside the existing stem tap. Pure functions, no allocation, safe on the audio thread.
//
// Angles are in degrees, seen from above: 0 = straight ahead, +90 = right ear, -90 = left ear, 180 = behind.
// `headYaw` is how far the head has turned to the RIGHT (clockwise from above), in the same degrees.
// CoreMotion's attitude.yaw grows when the head turns LEFT, so the caller passes `-yaw * 180 / pi`.
//
// The ear model per stem and bin, from the angle `relativeAngle(stem:headYaw:)`:
//   - ITD (Woodworth, spherical head a = 8.75 cm, c = 343 m/s): the far ear hears the stem
//     (a / c) * (phi + sin phi) seconds later, phi = the lateral angle asin(sin(angle)) in radians, |phi|.
//     90 deg gives 0.656 ms on the left ear; 0 and 180 give no delay.
//   - Head shadow (Brown-Duda one-pole, magnitude only): |H(alpha, f)| = sqrt((1 + (alpha x)^2) / (1 + x^2)),
//     x = pi f a / c, alpha(t) = 1.05 + 0.95 cos(t / 150 deg * pi), t = the angle between the stem and that
//     ear's axis (right ear +90, left ear -90), 0...180.
//     Each ear's gain is |H| divided by the front value |H(alpha(90), f)| and capped at 1, so a stem in front
//     is exactly 1 on both ears, and no ear is ever louder than the plain sound.
//   - Behind: a high shelf down to -6 dB, gain 1 - rear * 0.5 * f^2 / (f^2 + 4000^2), rear = max(0, -cos(angle)).
//
// Rules that must always hold (pinned in Tests/StemStageMathTests.swift):
//   - Stage off: StemProcessor output is bit-exact today's output.
//   - Mono-compatible: an angle of 0 (or 180) gives the same response on both ears.
//   - No ear gain above 1 for any angle and frequency.
//   - Bin 0 and bin size/2 get a real response (no phase), so the packed inverse stays two real channels.
//   - Turning the head +30 moves every stem -30.

// Where each part stands, in degrees (see the angle rules above).
struct StageLayout: Codable, Equatable, Sendable {
    var voice: Float = 0
    var drums: Float = 180
    var bass: Float = -110
    var other: Float = 110

    // The default: voice in front, drums behind, bass back left, other back right.
    static let around = StageLayout()
    // Wide (autopilot default for the plan's "+-60/+-150"): bass and other to the front sides, drums behind.
    static let wide = StageLayout(voice: 0, drums: 180, bass: -60, other: 60)

    // The angles the audio thread uses this moment: each stem relative to the head.
    // `lean`: the part you look at gets louder (StemLean.swift).
    func input(headYaw: Float, sampleRate: Double, lean: Bool = false) -> StageInput {
        StageInput(on: true, lean: lean, sampleRate: sampleRate,
                   voice: StageMath.relativeAngle(stem: voice, headYaw: headYaw),
                   drums: StageMath.relativeAngle(stem: drums, headYaw: headYaw),
                   bass: StageMath.relativeAngle(stem: bass, headYaw: headYaw),
                   other: StageMath.relativeAngle(stem: other, headYaw: headYaw))
    }
}

// What StemProcessor.process gets each buffer. `on == false` means today's path, bit for bit.
// The angles are already relative to the head (StageLayout.input).
struct StageInput: Equatable, Sendable {
    var on = false
    var lean = false        // lean in to solo (StemLean.swift); only counts while `on`
    var sampleRate: Double = 48_000
    var voice: Float = 0
    var drums: Float = 0
    var bass: Float = 0
    var other: Float = 0

    static let off = StageInput()
}

enum StageMath {
    static let headRadius = 0.0875      // metres
    static let speedOfSound = 343.0     // metres per second
    static let alphaMin = 0.1
    static let thetaMin = 150.0         // degrees
    static let backShelfHz = 4000.0
    static let backShelfDepth = 0.5     // gain at the top of the shelf, straight behind
    static let yawSmoothing: Float = 0.08   // seconds, one-pole

    // Into (-180, 180]. Examples: 190 -> -170, -180 -> 180, 540 -> 180, -190 -> 170, 0 -> 0.
    static func wrap(_ degrees: Float) -> Float {
        var x = fmodf(degrees, 360)
        if x <= -180 { x += 360 } else if x > 180 { x -= 360 }
        return x
    }

    // The stem's angle as the turned head hears it. Examples: (0, yaw 30) -> -30; (-170, yaw 30) -> 160.
    static func relativeAngle(stem: Float, headYaw: Float) -> Float {
        wrap(stem - headYaw)
    }

    // Woodworth: seconds between the near and the far ear. 90 or -90 -> 0.000656; 0 and 180 -> 0;
    // 30 and 150 -> 0.000261.
    static func interauralDelay(angle: Float) -> Double {
        let phi = abs(asin(sin(Double(angle) * .pi / 180)))
        return headRadius / speedOfSound * (phi + sin(phi))
    }

    // The far ear gets the delay: a stem on the right (angle > 0, not 180) delays the left ear.
    // 90 -> (left 0.000656, right 0); -90 -> (0, 0.000656); 0 -> (0, 0).
    static func earDelays(angle: Float) -> (left: Double, right: Double) {
        let a = wrap(angle)
        let tau = interauralDelay(angle: a)
        if a > 0 && a < 180 { return (tau, 0) }
        if a < 0 { return (0, tau) }
        return (0, 0)
    }

    // Brown-Duda magnitude for one ear. `t` = degrees between the stem and the ear's axis, 0...180.
    static func shadow(earAngle t: Double, frequency f: Double) -> Double {
        let alpha = (1 + alphaMin / 2) + (1 - alphaMin / 2) * cos(t / thetaMin * .pi)
        let x = .pi * f * headRadius / speedOfSound
        return ((1 + alpha * alpha * x * x) / (1 + x * x)).squareRoot()
    }

    // Per-ear magnitude at `frequency` Hz, shadow and back shelf together, each in 0...1.
    // Examples (accuracy 0.001): (0, any f) -> (1, 1); (90, 0 Hz) -> (1, 1); (90, 10 kHz) -> (0.402, 1);
    // (-90, 10 kHz) -> (1, 0.402); (90, 1 kHz) -> (0.877, 1); (180, 10 kHz) -> (0.569, 0.569).
    static func earGains(angle: Float, frequency f: Double) -> (left: Float, right: Float) {
        let a = Double(wrap(angle))
        let front = shadow(earAngle: 90, frequency: f)
        let right = min(1, shadow(earAngle: abs(Double(wrap(Float(a - 90)))), frequency: f) / front)
        let left = min(1, shadow(earAngle: abs(Double(wrap(Float(a + 90)))), frequency: f) / front)
        let rear = max(0, -cos(a * .pi / 180))
        let back = 1 - rear * backShelfDepth * f * f / (f * f + backShelfHz * backShelfHz)
        return (Float(left * back), Float(right * back))
    }

    // Fills bins 0...size/2 of both ears' complex responses for one stem at `angle` (relative to the head):
    // gain * (cos(2 pi f tau), -sin(2 pi f tau)), f = k * sampleRate / size. Bin 0 and bin size/2 get
    // (gain, 0). Each pointer must hold size/2 + 1 floats. Does not allocate.
    static func fillResponse(angle: Float, sampleRate: Double, size: Int,
                             leftRe: UnsafeMutablePointer<Float>, leftIm: UnsafeMutablePointer<Float>,
                             rightRe: UnsafeMutablePointer<Float>, rightIm: UnsafeMutablePointer<Float>) {
        guard size >= 2 else { return }
        let delays = earDelays(angle: angle)
        let half = size / 2
        for k in 0...half {
            let f = Double(k) * sampleRate / Double(size)
            let g = earGains(angle: angle, frequency: f)
            if k == 0 || k == half {
                leftRe[k] = g.left; leftIm[k] = 0
                rightRe[k] = g.right; rightIm[k] = 0
                continue
            }
            let pl = 2 * Double.pi * f * delays.left
            let pr = 2 * Double.pi * f * delays.right
            leftRe[k] = g.left * Float(cos(pl)); leftIm[k] = -g.left * Float(sin(pl))
            rightRe[k] = g.right * Float(cos(pr)); rightIm[k] = -g.right * Float(sin(pr))
        }
    }

    // StemProcessor packs left as the real part and right as the imaginary part into one transform.
    // Given X(k) = (a, b) and X(size - k) = (c, d), the two channels' spectra at bin k are
    //   L = ((a + c) / 2, (b - d) / 2),  R = ((b + d) / 2, (c - a) / 2).
    // For k = 0 or size/2 pass the bin as its own mirror.
    @inline(__always)
    static func unpack(a: Float, b: Float, c: Float, d: Float) -> (lRe: Float, lIm: Float, rRe: Float, rIm: Float) {
        ((a + c) / 2, (b - d) / 2, (b + d) / 2, (c - a) / 2)
    }

    // The way back: Y(k) = L + i R and Y(size - k) = conj(L) + i conj(R), so one inverse gives both channels.
    // pack(unpack(X(k), X(size - k))) == (X(k), X(size - k)).
    @inline(__always)
    static func pack(lRe: Float, lIm: Float, rRe: Float, rIm: Float)
        -> (re: Float, im: Float, mirrorRe: Float, mirrorIm: Float) {
        (lRe - rIm, lIm + rRe, lRe + rIm, rRe - lIm)
    }

    // One-pole smoothing of the head yaw along the short way round. 170 -> -170 with dt = tau moves
    // 20 * (1 - e^-1) = 12.64 deg through 180 and gives -177.36. A huge dt lands on the target.
    static func smoothYaw(current: Float, target: Float, dt: Float, tau: Float = yawSmoothing) -> Float {
        guard tau > 0 else { return wrap(target) }
        let step = wrap(target - current) * (1 - expf(-max(0, dt) / tau))
        return wrap(current + step)
    }
}
