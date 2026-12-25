# Plan: the band around your head (owner idea 2, 2026-12-19)

Goal: in the stem mixer, a "Stage" switch places voice, drums, bass and other around the listener. With AirPods, the
band stays fixed in the room as the head turns (CMHeadphoneMotionManager yaw). Without head tracking it is a fixed stage.

## What exists (scout, 2026-12-19)
- Stems are per-bin masks from the server, applied in the song item's one MTAudioProcessingTap
  (Sources/Core/StemMix.swift `StemProcessor`, Sources/App/Sound/StemStage.swift `StemShared`, StemMixerModel.swift).
  No second player, no AVAudioEngine for stems. Tap order: voice stage, mixer stage, EQ. Latency 2048 frames.
- No CoreMotion head tracking yet; `NSMotionUsageDescription` exists (project.yml:72, steps text).
- Fake mode (-FakePlex) has no masks, so the mixer changes nothing in tests.

## Decision (autopilot default, noted in TODO.md)
- **Own binaural panner inside the existing tap, not AVAudioEnvironmentNode.** The environment node needs AVAudioEngine,
  which would mean a second player and breaking the "one tap per item, only numbers change" rule (DESIGN.md:206, :218).
- Per stem: masked spectrum, then per-ear gain (ILD), a delay of up to ~0.66 ms (ITD), and a head-shadow low-pass on the far
  ear, from the angle `stemAngle - headYaw`. Summing happens in the frequency domain where possible (delay = phase shift per
  bin, shadow = per-bin gain), so it stays at ONE inverse STFT per channel, not four.
- Default stage angles: voice 0 deg (front), drums 180 (behind), bass -110 (back left), other +110 (back right). The
  "Wide" preset is ±60/±150.
- Head yaw is pushed into `StemShared` at most 30 times a second, from a CMHeadphoneMotionManager handler that only runs
  while Stage is on and the sheet or song needs it (DESIGN.md:227: no timers, no polling). Smoothed (one-pole, ~80 ms).
  Recenter button; no motion in fake mode (-FakeHead gives a fixed yaw script for tests).

## Pieces
1. HARD, me: contract in Sources/Core/StemStageMath.swift (`StageLayout`, `EarGains`, `func earResponse(angle:bin:rate:)`,
   `func relativeAngle(stem:headYaw:)`) + pinned tests (front = equal ears, 90 deg = louder right ear and ~0.66 ms
   left delay, 180 = equal ears with less highs; yaw +30 moves every stem -30).
2. HARD, builder: StemProcessor change (per-bin ear responses, still one inverse per channel), CPU benchmark with a budget
   (before/after numbers on CI; must stay under 2x of today's stem tap).
3. builder: HeadTracker (CMHeadphoneMotionManager wrapper, -FakeHead), StemMixerModel wiring, Stage switch + Recenter in
   StemMixerSheet (ids stemStage, stemRecenter), NSMotionUsageDescription text mentions AirPods head movement.
4. local worker: extra unit tests with given values; doc comments.
5. UI test: StemMixerUITests gains Stage switch on/off + Recenter exist; fake masks are still missing, so the sound itself
   is only checked by unit tests and by hand on the owner's AirPods.

## Rules that must always hold
- Stage off = output identical to today (bit-exact test).
- Mono-compatible: with all stems at 0 deg and yaw 0, both ears get the same signal.
- Saver/still look: the sheet shows no moving head graphic in Saver (stillLook), `.fxMarker` on any animation.
- Mixer stays off during AutoMix blends (DESIGN.md:231), Stage too.

## Not checked from Zima
- Real head tracking and how it sounds: only on the owner's AirPods.
- HealthKit/AltStore not involved here.
