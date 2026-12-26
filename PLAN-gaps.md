# Gaps between songs (branch `gaps`, off skins d5e2446)

Owner on build 769: "Still some gaps when loading/mixing/gapless playback". No phone log. Never merge into skins or main without the owner's OK.

## Suspect (a): mixer or Stage switched mid-song

O = the playing song, N = the next one (waiting prerolled on the spare player), D = one mixer window (2048 frames = 46 ms at 44.1 kHz).
Once the mixer has run on a song, the song stays D late until a jump, even after the mixer is switched off. `StemMixerModel.delay(ofItem:)`
only answers D while the mixer is wanted NOW.

- Switched off mid-song, N prepared after: O is D late, N is not, the fade does not wait: 46 ms of O are lost.
- Switched off after N was prepared: both are D late, the fade does not wait: about 46 ms of silence.
- Switched on after N was prepared: N starts on time, then falls back D in its first moments (heard twice).
- Switched on before N is prepared: in step already.
- Karaoke adds no delay.

Tests: `Tests/MixerDelayTests.swift` (what the tap really does against what the hand-over is told).

### Fix, written and green (d2ed776, edfae32)
1. The tap notes each item's real delay under the StemShared lock, in a small fixed table (64 slots by token): rate, frames late now,
   frames late before, the item frame where it changed (after a jump, before = now). The tap keeps the note and writes it whenever it has the lock.
   Main side: `StemShared.shared.delay(ofItem:at:)` (0 = unknown). It replaces `StemMixerModel.delay(ofItem:)`; the tests then ask it.
2. Tap rule: when the mixer is wanted and the buffer is the first OR follows a jump, engage at once (today a song that jumped waits until
   `filled`), so N can be made late by a new preroll.
3. `runHandover`: dO = O's delay at the splice, dN = N's. Start the spare at splice + wall(dO) - wall(dN); fade at splice + wall(dO).
   `onPlan` stays relative to the splice; correct `lateFadeOK`'s `spareSeconds` for the shift; `plannedHost` = the spare's start.
4. Mixer wanted and dN == 0: prime N again with a forced seek (`prerollAgain` skips the seek when it is already at the spot). Check that
   AVPlayer really runs the tap again, else seek away and back.
5. Mixer switched while the start is planned and more than about 0.6 s remain: `disarm()` + `scheduleHandover()`, through a hook
   StemMixerModel calls. Closer than that: leave it.
Audio thread rules: no allocation, blocking locks, logging, arrays or retain/release.
A simulator hand-over test of (a) needs 44.1/48 kHz fake songs: `FakeTone` files are 8 kHz, which the mixer does not support, and
`StemMixerModel.isFake` answers 0.

## Suspect (b): a jump in a song that began while downloading
`seek(to:)` reloads the finished file (`reason: "exact"`) through `loadCurrent`. Fake mode never streams (`readyFile` always returns a file), so
measuring needs a test hook: a fake song played through SongStreamLoader/SongDownload that then "lands". Compare the pause with a plain jump.
Only if the numbers say so: get the exact item ready on a spare player (seek + preroll) while the old one plays on, then swap.

## Suspect (c): dropped joins
`dropQueuedBlend` falls back to the plain change and does not plan a new join itself (check whether anything else does).
`BlendHandoverSimTests.testDroppingABlendNearTheEndDoesNotFreezeTheSong` prints `SONGCHANGE afterDropMs= afterPlainMs= stallMs=`. Still to
measure: the silence after a dropped GAPLESS join against a real join and a plain change.

## Results
- 2026-12-26, CI run 51921413327 (test only, no fix):
  - (a) PROVEN at the tap: after the mixer or Stage is switched off mid-song the song is 2048 frames late and the hand-over is told 0.
    `testMixerSwitchedOffMidSong` and `testStageSwitchedOffMidSong` fail on purpose until the fix. Switched on mid-song: told right at the
    end, but a prerolled next song still changes from 0 to 2048 in its first moments (step 4 above).
  - Karaoke ruled out: 0 frames late before and after the switch.
  - (c) dropped AutoMix blend: next song after 1778 ms, plain change 1838 ms, longest stall 2 ms. So the drop itself costs nothing over a
    plain change (the simulator is slow; only the difference counts). Dropped gapless join: not measured yet.
  - (b) not measured yet.
- 2026-12-26, CI run 52006627159 (fix for (a), edfae32): (a) FIXED. All 8 MixerDelayTests and 4 MixerHandoverSimTests pass; in every
  hand-over the planned delays equal what the taps really did (`heardMs`), start error 7 ms at most.
  `BlendHandoverSimTests.testPauseSeekAndSkipJustBeforeASplice` failed its first try (line 235) and passed the retry; it is a known flaky
  test from before this branch, but not shown to be unrelated: watch it in the full run.
  Learned: a preroll does not always run the tap (the simulator often waits for the start), so after a jump the note must be cleared.
- 2026-12-26, CI run 52001126011: (b) jump after a download 811/1030/838/816 ms, plain jump 392/494/484/491 ms; medians 838 and 491.
  About 350 ms extra: WORTH FIXING, not started.
- Same run: (c) silence with 1.5 s + 1.0 s quiet edges: real join 886/895 ms, dropped join 3950/3950, plain change 3950/3954.
  RULED OUT: a dropped join costs nothing over a plain change.

## Still to do
1. Fix (b) in `seek(to:)` (the `reason: "exact"` branch): get the exact item ready on a spare player while the old one plays on, then swap.
   Cover a second jump, pause, skip or song end during the wait, and a paused song. Proof: `GapMeasureSimTests` before and after.
2. Read `git diff d5e2446..gaps` against this file, full CI run green on 4 shards, docs, build on the `test-build` release, ask the owner.
