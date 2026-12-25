# Plan: lean in to solo (owner idea AirPods set (d), 2026-12-19)

Goal: with Stage on and AirPods in, turn toward a part of the band and it gets louder while the rest steps back.

## Decision (autopilot defaults, noted in TODO.md)
- Switch "Lean in to solo" in the mixer sheet's Stage section, shown only while Stage is on. OFF by default. Key `stems.stage.lean`.
- Cone: full effect within 20 degrees of a part, starts at 50 degrees.
- How much: the part you look at +3 dB, the rest -9 dB. Glide 0.25 s (about 0.75 s to settle), in and out alike.
- Facing forward is the resting position: the voice gets +1.5 dB and nobody is pulled down. Otherwise the band would be
  quiet all the time you are not turning. To hear only the voice there is already the "Only voice" chip.
- A part whose slider is at 0 pulls nobody down.
- "Wide" needs the smallest turn (bass and other at 60 degrees). In "Around" they stand at 110, so the effect starts at a
  60 degree turn and is full at 90 (head plus shoulders); drums are straight behind.

## Pieces
1. HARD, me: `Sources/Core/StemLean.swift` (math), the gain glide inside `StemProcessor.placeStems`, `Tests/StemLeanTests.swift`.
2. builder (audio tap, saved setting and UI across several files): StemSharedState.stageLean, the tap passes it on and runs
   the peak limiter while leaning, StemSettingsStore, StemMixerModel.leanOn, the switch, UI test with `-FakeHead`.
3. local worker: settings-store unit test, after the merge.

## Rules that must always hold
- See the header of `Sources/Core/StemLean.swift`.
- The peak limiter used to be skipped with a flat EQ and no even volume. While `StemProcessor.leaning` is true it must
  run, or a lifted part can clip.
- No new timers, no new motion manager: it uses the yaw Stage already gets from HeadTracker.

## Not checked from Zima
- Real AirPods: whether the cone, the amounts and the glide feel right, and whether the head yaw drifts enough to lean by itself.
