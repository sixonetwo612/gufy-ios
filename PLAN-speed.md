# Speed: what the recordings show and the fix contract (branch `speed`, off `skins`)

Before and after numbers: DESIGN.md "Speed measurements".

## Status (2026-12-26)
- Fixes 1 to 5: done.
- Fix 6 (start-up library load off the main thread): left out for now. The simulator shows no clear start-up gain or loss, and its largest entry may not exist on a phone. Decide after timing start-up on the phone.
- Fix 7: `PinMenu` finds its album by id without a search. Artists is still the heaviest list and the reason is unknown: the recordings kept missing the scrolling. Next idea: overlapping background samples instead of 6 s pieces.
- Fix 4 is OPEN: Albums and Artists stutter more in the simulator with the new cover code, and decoding one cover at a time did not clearly fix it (numbers in DESIGN.md). Compare on the phone: app from run 51891054869 (new covers) against run 51881684268 (old covers, branch `speed-try-c`, all other fixes). If the old one is smoother, put the old loading back or find a way to have covers ready before the row is drawn.

## Recordings (run 51802167097, artifact `tests-shard-0/profile/`)
Shares of the main thread's samples under `main`. The 25 s recording also holds idle time and work after the first picture, so these are shares, not milliseconds.

Start-up (1223 samples): 
- `GufyApp.init` 232, of which `AppModel.init` 155 (JSON decode of the library, `LibraryIndex` sort).
- `WeatherMixShelf.mixTracks()` 144: walks all 50,000 songs in a view body.
- `MixCard` -> `MixesModel.tracks(of:)` 119: builds a dictionary of all songs in a view body.
- `CoverStore.image` 112: covers read (and maybe decoded) on the main thread.
- System code loading types for the first time (`forEachLoadCommand`, 369, can overlap the rows above). Largest single entry. It runs in the simulator's loader, so it may be much smaller on a phone: check there before chasing it.
So the unexplained ~3.6 s is partly the two mixes and the covers; the rest is not pinned down.

Refresh: `AppModel.adopt` 438, of which `LibraryIndex.init` 196 and JSON encode of the library 159.
Artists: the recording mostly caught start-up, so why scrolling is heavy there is still unknown.

## Fixes, in order
1. Lists that build everything. `LineupHome`: LazyVStack. `ContactSheetHome`: only the tiles near the screen, mosaic computed once per library change. Same positions and look.
2. Mixes. Compute mix songs once per library change, not in a body; share one id -> song dictionary. Same songs in the same order.
3. Refresh and playlist edits. Build `LibraryIndex` and save off the main thread. `fold()` each name once before sorting, not inside the comparators.
4. Covers. Read, decode and shrink off the main thread (`ArtImageLoader.decode` already does this with ImageIO). Give the cache a memory limit.
5. Home models. `WithHomeModel.homeModel()` and `ChainHome.rows` sort all albums on every redraw: cache per library change.
6. Start-up library load: after 1-5 are measured. Moving it off the main thread needs a first screen without a library.
7. Artists, then Stencil/Chain/Sandwich/Time and search, only if still slow after 1-5. Suspect, not proven: `PinMenu` searches all albums for each cell.

## Rules that must always hold
- Only the newest library wins: a slow older index or save may never replace a newer one, in memory or on disk.
- An edit made while an index is being built is not lost, and sign-out leaves no library behind.
- Models are changed only on the main actor; off-main work gets plain Sendable values.
- `LibraryIndex` gives the same order and search results as before (tests compare old and new on `SpeedLibrary`).
- A cover never shows on the wrong album after a fast scroll. A cancelled load changes nothing.
- Classic's look is unchanged. Saver and Low Power stay free of blur and animation. No Rust.
Fixes 3 and 4 are hard pieces (threads): read the diff against this list before merging.

## Budgets
In `SpeedMeasureUITests`, about twice the Debug after-numbers (run 51824077594), because the full CI run is a Debug build on Macs of very different speed. They catch a big slowdown, not a small one. `testScrollLookContactSheet` took 66 s in Debug (limit 180 s, run 51855362255).

## To check on the phone
Start-up time, a library refresh and a playlist edit while scrolling, and scrolling Contact sheet, Lineup, Artists and Albums (covers now appear a moment after the row on a fast scroll). The weather card shows up a moment after Home.
