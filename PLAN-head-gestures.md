# Plan: nod to like, shake to skip (owner idea AirPods set (c), 2026-12-19)

## Why this one first
- Heart-rate DJ (a) and Wind-down (b) need HealthKit. AltStore free signing cannot give it: AltSign only knows the
  App Groups and Inter-App Audio capabilities (`AltSign/Capabilities/ALTCapabilities.m`), and AltStore
  (`FetchProvisioningProfilesOperation.updateFeatures`) only turns those on for the App ID, then signs with the
  profile's entitlements, so a HealthKit entitlement is dropped. (a) and (b) wait for the paid account.

## What exists (scout, 2026-12-19)
- `Sources/App/Sound/HeadTracker.swift`: CMHeadphoneMotionManager wrapper, smoothed yaw only (`onYaw`), used by
  StemMixerModel for Stage. `-FakeHead` = no CoreMotion, fixed yaw 0.
- Like: `ListeningModel.likeIfNeeded(_:)` (ListeningModel+Like.swift). Skip: `PlayerModel.next()`.
- Feedback: `Haptics` (respects "Haptics on buttons"), `UndoCenter.offer(_:undo:)` banner.

## Decision (autopilot defaults, noted in TODO.md)
- Settings switch "Nod to like, shake to skip", OFF by default (motion permission and battery).
- Listens only while the switch is on, music is playing and AirPods motion is available. Paused = stopped.
- Nod = like the playing song (never unlikes; already liked = a soft tap only). Shake = next song.
- Feedback: light haptic plus the undo banner ("Liked with a nod" / "Skipped with a shake", Undo = unlike / previous).
- Gestures from raw (unsmoothed) pitch and yaw at the sensor rate (~25/s), not the 30/s smoothed Stage yaw.
- One CMHeadphoneMotionManager for the whole app, shared by Stage and gestures.
- Thresholds in `HeadGestureSpec` (nod >= 10 degrees down then up, shake >= 3 swings of 12 degrees, quiet 0.6 s
  before, cooldown 1.5 s). Tuned for the owner's AirPods later.

## Pieces
1. HARD, me: contract and detector `Sources/Core/HeadGesture.swift`, pinning tests `Tests/HeadGestureTests.swift`.
2. builder: HeadTracker shared manager + raw attitude callback + `-FakeHeadGesture nod|shake` script;
   `Sources/App/Sound/HeadGestureController.swift` (start/stop rules, like/next, haptic, banner, log);
   Settings row; `UITests/HeadGestureUITests.swift` (switch in fake mode, fake nod shows the banner).
3. local worker: doc comments and a TODO/DESIGN pass after merge.

## Rules that must always hold
- See the header of `Sources/Core/HeadGesture.swift` (nod starts down, bursts need quiet before and after,
  bobbing to the beat never fires, diagonal = nothing, cooldown).
- Never listens with the switch off or the music paused; never unlikes from a gesture.
- Stage keeps working exactly as before (same smoothed yaw, same recenter).

## Not checked from Zima
- Real AirPods: pitch sign (chin up = positive is assumed), thresholds, false fires while walking or bobbing,
  whether gestures arrive with the app in the background or the screen locked.
