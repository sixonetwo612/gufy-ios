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

- 2026-12-26, the flaky test at line 235 (log of run 52006627159, shard 0): most likely the OLD flakiness, not this branch. The song after
  `next()` had not started 2.5 s later on a starved machine (longest main stall 1527 ms, 4 s busy in all, "skipping cycle due to overload"
  from the sound system). `next()` goes through `loadCurrent`, where this branch only added a test hook that is nil there, and the mixer
  was off (`mixerLateMs=0/0`). Run 47462588144, long before this branch, failed the same way (0.37 s played, wanted over 0.5).
  Not proven by a repeat run: look at it again if it fails twice in the full run.

## Design for (b) (settled 2026-12-26, WRITTEN: "exact jump" in PlayerModel.swift)
All in `Sources/App/PlayerModel.swift`; `completeHandover` is the model for the swap.
- State `exactJump`: id, spare, item, token, old item, target, version, task, start time. Started in `seek(to:)` instead of
  `loadCurrent(reason: "exact")` when the song is PLAYING. Paused, or in the soft pause: keep `loadCurrent(play: false, ...)`, nothing is heard.
- Start: `resetBlend()` (drops a lined-up blend as now; it must also cancel an `exactJump`, so skip, new song and stop are covered).
  Old player `actionAtItemEnd = .pause`, so its end cannot move the queue on; back to `.advance` on cancel. While waiting,
  `scheduleAutoMix`, `scheduleGapless` and `scheduleHandover` do nothing.
- `elapsed()` answers the target while waiting (progress bar, saved spot, `previous()`).
- Task: new token, `attachAndWait(continuesPrevious: true, song: track, previous: track)`, `register(presetToken:)`, insert in the spare, wait for
  `.readyToPlay` (about 4 s at most), `primeSpare` at the target, check the version, `setRate(atHostTime: now + 0.1 s)` at volume 0,
  fade from start + wall(inLate) over about 30 ms, swap. Then the bookkeeping of `loadCurrent`: `trackStarted(retry: true)`, loadGeneration,
  itemStartedAt, savedPosition, currentHow, forgetQueued, `syncPreload(force: true)`, startPrefetch, publishNowPlaying, scheduleAutoMix,
  tellKaraoke, stem `positionChanged()`, and the log line with `reason=exact` (GapMeasureSimTests counts it).
- Second jump: same spare and item, new target, version + 1, cancel pending seeks and prerolls; the ONE task goes round again.
- Pause: hold the spare at once, volumes back to 1, version + 1; the task swaps silently after the soft fade; play again = heard swap.
  `speedChanged()` holds too, and sets the spare's speed and pitch.
- `tidyTokens()` keeps the spare's items. Fall back to `loadCurrent(reason: "exact", startAt: target)` when the spare is not ready in time or
  fails, the old item fails, or the current item changes by itself. `freePausedExtras()` does that reload first.
- Karaoke: `VoiceShared` knows one item number, and the voice stage skips any other, so the voice would be heard for a moment after the
  swap. Add a second accepted number (`nextToken`, plain Int in `VoiceSharedState`, same offsets because it is the same song), set under
  the lock BEFORE the preroll, cleared on cancel and by `setItem`. Nothing new on the audio thread but one compare.
- Report for tests: wait ms, silence ms, start error ms. The old numbers (838 / 491) are tap-to-new-spot times; the old song now plays on
  during that wait, so give BOTH the tap-to-new-spot time and the silence, and do not mix them up.
- Tests: second jump, soft and hard pause, pause then play, skip, song end during the wait, lined-up blend, paused song, history not counted
  twice, karaoke voice still gone after the swap.
- As written, beyond the design: within 1 s of the song's end, or when the song is changing at that very moment, the old way is used; a
  pause, play or new speed makes the spare's sound again (what was made during a soft pause is silent); after 8 s the file is loaded directly.

### (b) before and after (CI run 52019663104, same machine, 4 songs each; medians)
| Jump | tap to new spot | silence |
|---|---|---|
| after a download, old way | 559 ms | 559 ms |
| after a download, spare player | 154 ms | 0 ms (the old spot plays on) |
| plain jump (not changed) | 490 ms | 490 ms |

Both numbers come from the players' own clocks (`GapMeasureSimTests`), not from a recording. All 11 ExactJumpSimTests and
`TapSoundTests.testKaraokeOnTheNextItem` passed on the first try.
Settled 2026-12-27: in run 52019663104 the swap in `testTheSongEndsDuringTheWait` came about 2.6 s after the 2.5 s hold (waitMs 5142). Most likely
the CI machine, not our code: Apple's file player sat 2.24 s between two of its own log lines while opening the file, the same two lines are 4 ms
apart in run 52026668438 (waitMs 2669, loadMs 41, primeMs 4), and the simulator logged an audio overload just before. No code change for it.
Idea, not started: a plain jump is now the slower one (490 ms of silence); the same spare-player swap could serve it too.

## Review of (b), 2026-12-27
Read against this plan: Sources diff, MixerDelayTests, BlendHandoverTests. Two defects found and fixed (1cbc555):
- A jump while an AutoMix blend was lined up or being made lost that blend for good: the pair stayed in `blendTried`. `testALinedUpBlend` now
  wants the blend back and played.
- `gaplessMarkReached` could plan a join on the old player at the moment of a jump: it now stops while a jump waits.

## A busy phone at the hand-over, 2026-12-27
Full run 52031694740 failed `testMixerSwitchedOffBeforeTheBlendIsMade` twice (old song planned 46 ms late, "heard" 0). Runs 52039618997 and
52039634712 name the item in the tap log lines: the old song was 46 ms late when the fade began, as planned, every time. On a held-up machine
(fade 112 to 611 ms instead of 30) the system then built its tap anew during the fade, which empties the delay note, and the app read the note
after the fade. The sound plan was right; the reading now happens when the fade begins. Why the system rebuilds the tap there is not known.
New test: the main thread held up for 0.2 s at the splice.

## Still to do
1. Done 2026-12-27: full CI run 52043515803 (commit fd89fa4) green on 4 shards. Shard 1 needed a second attempt: the simulator could not start
   the app for four ArtUITests (known, see TODO.md); all sound tests passed the first time.
2. Done 2026-12-27: build 898 is on the `test-build` release.
3. The owner listens to build 898 and says whether to merge into skins.
