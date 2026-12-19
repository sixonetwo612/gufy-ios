# PLAN: AR album shelf (idea 3, owner 2026-12-19: "3 love it add it")

Goal: from the Library, open a curved shelf of your albums floating in the room (cover, pendant above, name logo below), tap one to play it.

## Done when
- Unit tests (Tests/ShelfLayoutTests.swift) pin the layout math in Sources/Core/ShelfLayout.swift.
- UI test (UITests/ARShelfUITests.swift, -FakePlex -FakeArt) opens the shelf from the Library, sees `arShelfView` and the status label, closes it.
- CI green on all 4 shards; TODO.md and DESIGN.md updated.
- Not checkable here: real AR (camera, room tracking, tap feel). Only on the owner's phone.

## Defaults (autopilot picks)
- Entry: a toolbar button "Shelf" (cube icon) on the Library albums page, id `arShelfButton`; opens a full-screen cover `arShelfView`, close button `arShelfClose`, status label `arShelfStatus` ("18 albums" / "Move your phone to find the room").
- Which albums: newest added first, up to 18 (6 per row, 3 rows).
- Layout: a curved wall 1.2 m from you, centred straight ahead where the phone points when the shelf opens; covers 26 cm, 6 cm apart; top row 20 cm above eye level; rows 42 cm apart. World-anchored (you can walk around it). No plane detection needed.
- Each album: cover (CoverStore image, flat square), pendant 9 cm hanging above it if the album has one (ArtStore), name logo below (owner logo if present, else the title as 3D text). Unlit materials so covers keep their real colours.
- Tap: the cover pops 5 cm toward you, a light haptic, and the album plays from track 1 (no shuffle); the shelf stays open. Tapping a pendant or logo counts as its album.
- No AR (Simulator, fake mode, no camera permission): the same shelf in a non-AR RealityKit view on a dark backdrop with drag-to-turn, so fake mode and UI tests can open it.
- Camera: NSCameraUsageDescription added ("Gufy shows your album shelf in your room.").

## Tasks
1. Contract (main, done): Sources/Core/ShelfLayout.swift (ShelfSpec, ShelfSlot, slots/popped/albums/entityName/albumID). Hard piece: written and reviewed by the main session.
2. Tests (local worker): Tests/ShelfLayoutTests.swift with values given by the main session.
3. RealityKit view + entry point + camera key + UI test (builder): several files, UI, RealityKit, async texture loading.
4. Docs: TODO.md / DESIGN.md (main at wrap-up).

## Risks
- No Swift on Zima: every check is a CI run (~25 min). Keep builder changes compilable first try.
- RealityKit API drift (iOS 18 SDK on Xcode 27): TextureResource from CGImage, ARView vs RealityView. Builder checks the SDK.
- UI tests can't tap a 3D entity reliably: tap-to-play is pinned by unit tests on the entity name mapping; the UI test only opens and closes.
- Memory: 18 textures at 512 px, fine.
