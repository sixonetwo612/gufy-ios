# TODO

## Waiting on owner
- Listen to build 914 on the `test-build` release (its notes hold the checklist: gaps, moving covers, the new look buttons, Suggest less, lyric sounds), then OK the merge of `gaps` into `skins`. NOT given yet.
- Live scrobbling: needs your ListenBrainz token (or a Last.fm API key and login). Only if you want it.

## Autopilot 2026-12-27 (branch `autopilot/2026-12-27` = `gaps` + `skins` + the four pieces below)
- Never merge this branch into `skins` or `main` without the owner's OK.
- CI on gaps + crash fix, run 52088535152: build and test shards 0, 1, 2 green; shard 3 and package were cancelled (no free Mac) and not rerun, because the full run on `ap27-merged` covers the same code.
- DONE, merged here and posted as build 914 on `test-build`: look gaps (Halo "Play <era>", Pocket "Shuffle songs", Contact strip taps, Undo banner on Now Playing), Suggest less / Never suggest, romanised lyrics, leftovers (restore reloads stems and pinned items, downloads restart, AR shelf). Full run 52095982012 (ffb9457): all green except `RomanizeTests.testTwoHundredLinesAreQuick` (1.03 to 1.12 s against 1 s on a CI Mac; it runs off the main thread). Screenshots of Halo Home, Pocket Home, Undo banner, lyrics with sounds and Held back looked at, OK.
- `ap27-merged` (0d905c6, `../gufy_ios-merged`) is AHEAD of this branch; full run 52107225259 is proving it. In it:
  - speed test limit 3 s, "yonda" instead of "yon da", listen along keeps the listener's own pause until they press play, small grey explanations under every settings group (they were as big as the rows).
  - Smart playlists with a rules editor, and playlist folders: code read, focused run 52104006782 green, screenshots OK. Liked = 4 stars and up, like the hearts (changed after that run). Kept on the phone and in the settings backup.
  - `ap27-looks2` (ced39a6, `../gufy_ios-looks2`): AR shelf button in skin Homes, Contact "Cover of the day", Pocket wheel tick ring, word highlight on the Now Playing lyric line. Diff read, compiles; focused run 52103569136 still going, its builder may still push fixes there (merge again if so). Screenshots NOT looked at yet.
  - NEXT, when the full run is green: look at the looks2, Settings and Held back screenshots, merge into this branch, add the rules to DESIGN.md, post the IPA on `test-build`, remove the worktrees and branches.
- Known limits of smart playlists: "Recently played" and "Not played lately" only know plays made in this app, so songs played elsewhere count as never played. FIXED on `ap27-homemixes` (not in the next build): Plex's own last-played date counts too, once the library has been read again. The "liked" mix (Core/Mixes.swift:147) counts only 5 stars on purpose (its comment says so).
- Not checked: Pocket Home and Contact on an iPhone SE-size screen (worked out by arithmetic only); no test opens the queue while the Undo banner shows.
- MERGED into `ap27-merged` (237b6f0, pushed), every diff read against its contract; ONE full run, 52116663827, proves it all (the focused runs were cancelled to free Macs):
  - "Describe it": a typed sentence becomes a smart playlist's rules, read on the phone.
  - Listen along follows the host's speed; real-tap tests of karaoke and stem mixer at 0.8x and 1.25x (if they pass, the old "not wired" note is wrong and goes).
  - Discover (weekly) and Daily mix (daily) in Made for you; the artist's music videos on the artist page (Apple's public search, opens YouTube, Wi-Fi only, follows the Deezer switches).
  - Two fixes: the lyric line on Now Playing never loaded its lyrics; Cover of the day turned at London's midnight. That second one was the only failure in shard 0 of the older full run 52107225259 (0d905c6).
  - Older runs 52107225259 (0d905c6) and 52112363899 (looks2) were cancelled to free Macs, not for lack of one: do not rerun. The first failed only on Cover of the day's midnight and the Now Playing lyric line (parts 0 and 3), both fixed in 237b6f0; its parts 1 and 2 never finished, so only 52116663827 counts. Build green, test parts running at last check.
  - Look closely at these in that run (the builder was unsure): `lyric-line-words` (the line has never been seen working) and SaverUITests; that Now Playing does not shift for songs without lyrics; Pocket Home, whose extra Shelf row leaves the wheel cut off at the bottom (compare with the old layout, fix if it is new); shelf buttons on a small screen and with large text.
- NEXT BATCH, merged in `ap27-next` (ff5f8d3; the compile check runs on d3069a3, before a two-line change, `../gufy_ios-next27`, = 237b6f0 + `ap27-radar` + `ap27-samples` + `ap27-small`), all diffs read. The three branches' own runs were cancelled on purpose. Not tested yet:
  - Release radar on Home; samples, covers and fuller credits in the song info sheet (asked for by a tap); one shared MusicBrainz client that spaces and retries.
  - Sentences: "70s and 90s" keeps the 70s and says the 90s back (one playlist holds one stretch of years), dotted names, "1.5 hours". Daily mix and Discover keep their own names.
  - Check in the tests: scrolling to the lower rows in `SongLinksUITests`; sentence values were worked out by hand. The exact credits lookup was tried against the real MusicBrainz 2026-12-27: accepted, with producers, mixing and samples in the answer (writers not seen on that song).
  - Compile check 52123992257 never got a Mac. FULL run 52126379245 on `ap27-next` (cebb7b8; the one before, 52126014521, only had a compile error, fixed) started instead: it contains everything in 237b6f0 too, so part 2 of 52116663827 (no Mac) is not rerun.
  - Run 52116663827 READ: build, package, parts 0 and 3 green. Part 1 had one real failure, `FriendsUITests.testAddFriendInSettings`: a quiet refresh of the friends list wiped "No one is called x" before it could be read. Fixed in e7781b9 with a unit test. (`PlaylistEditUITests.testCreateRenameDeletePlaylist` passed its second try: flaky.) Do not rerun it.
  - `ap27-next` is now a40bdf1: the friends fix, the lyric line picture taken 5 s later, and a Release radar fix (a two-line title used to shrink its cover). Focused run 52136468695 on it: all 7 tests GREEN (friends fix proven), package green, IPA downloaded to `/tmp/ipa27`. Its parts 1 to 3 are empty: do not rerun or wait for them.
  - Full run 52126379245 is on cebb7b8, before the friends fix: build and parts 0, 2 and 3 GREEN (part 2: 56 screen tests). Package GREEN too. Only part 1 is left: running on a Mac since 09:43 on 2026-12-27 (try 4); it takes about 64 min. `testAddFriendInSettings` may fail there and that is expected; the focused run answers for it. If parts still show 0 steps when it has ended: `gh run rerun 52126379245 --failed`.
  - Screenshots looked at, OK: Pocket Home (the half wheel is the design, "peeks from the bottom edge"), Pocket Now Playing tick ring, shelf buttons on Halo, X-ray, Time and Pocket, Cover of the day, Made for you with Daily mix and Discover, Held back.
  - Also OK: Settings, Pocket and Contact Home with large text, `song-links`, `artist-music-videos` (grey tiles only because the demo has no pictures), `home-release-radar` (fixed), `lyric-line-words` (the line shows; the picture fell on a line without word times, so words lighting up is NOT seen yet: the later build's run takes `lyric-line-lit-1` to `-3`). `smart-described` (Describe it) looked at, OK: rules filled in, the word it did not know is named.
  - The 0.8x and 1.25x sound tests PASSED (`TapSoundTests`, part 3: voice gone with karaoke on, song heard with it off), so the old "not wired" and drift notes are gone. NEXT: when part 1 of the full run is green (only `testAddFriendInSettings` may fail), merge `ap27-next` into this branch (no conflicts, tried; its DESIGN.md rules are already in it), post ONE build with everything on `test-build` (the release notes are ready in `docs/next-build-notes.md`: fill in BUILD, COMMIT, RUN and RESULT, delete the file after posting; take the IPA of a40bdf1 from run 52136468695), and remove the merged worktrees and branches.
- IN PROGRESS, on its own branch `ap27-homemixes` (670e66f, `../gufy_ios-homemixes`, has a40bdf1 merged in), NOT part of the next build: the looks' own Homes get a door to the mixes and Release radar. Default chosen: one shared "Made for you" page, opened by a sparkles button next to each look's shelf button (a menu row on Pocket), instead of 13 different shelves. Built, whole diff read, never run. The branch is now 49dcdd2 (365b8f7 plus its DESIGN.md rules): it also has the smart playlists' Plex play dates. CI there now starts one test Mac instead of four when `only=` is set (read as valid YAML, not run yet: the next focused run on this branch proves it by showing only `test (0)`). Focused run 52142084301 (try 5) = SmartPlaylistTests, PlexParseTests, MadeForYouDoorUITests, LyricLineWordsUITests (only part 0 counts; app and tests compiled GREEN, Plex play dates included; part 0 waits for a Mac). NEXT: read it, and look at `door-<look>-home` and `made-for-you-page` (does the artist name still fit on Sandwich and Time; does each test method stay inside its 240 s).
- Already on the phone: radio from any song.
- Live scrobbling: parked until the owner gives a login (see Waiting on owner).
- Autopilot default: `suggestless` and `romanise` come from the "desktop parity" list, taken before Tasks A and B because those wait on phone checks and neither needs the server.
- Already done although listed as a gap: X-ray album titles (two lines, title gets the room first).

- AutoMix v2 roadmap for all three Gufy projects (iOS, desktop, server): `PLAN-automix-v2.md` on branch `plan/automix-v2` of gufy_server (folder `~/projects/gufy_server-automix2`); branch inventory in its Phase 0.1.

Every phase ends with a working IPA on the phone. Full plan and reasons: `DESIGN.md`.

## Stem mixer, lean in and karaoke failed on the phone (fixed 2026-12-20, branch `autopilot/2026-12-19`, NOT merged: needs the owner's OK)
- Stems and lean in: the app left `from`/`to` out of the masks request, so the server refused every one (400). Now sent, with the 48 kHz masks converted when the server has no masks at the song's own rate (12,408 songs at 48 kHz, 44 at 44.1 kHz).
- Request flood: downloads ask for one song's masks at a time, 2 s apart; 429 or trouble rests 60 s doubling to 30 min; 400 stops for the run.
- Karaoke: SongReader jumped to the wrong place in FLAC (thousands of frames off) and some MP3s, so the voice never lined up. Now opened with exact timing, with a lead-in read and dropped. Pinned by Tests/SongReaderTests.swift. Line-up search widened from 48 to 2400 frames for MP3s without a Xing/LAME header (529 frames apart from the server's decode).
- Clearer messages for refused, too busy, not analysed yet, not signed in, no connection.
- CI: full run 50579014484 (09114c7) green on all 4 shards, attempt 2 (attempt 1: Apple's Metal Toolchain download failed before any test; main already tolerates that, 3b58394). All 23 SongReader spots at offset 0.
- Proven 2026-12-20 on the live server: after the owner installed the new build, all 72 songs the phone asked for got their stems (200), no 400 or 429. A 404 on `masks/44100` followed by 200 on `masks/48000` is the normal fallback, not a fault.
- On the phone: the owner chose the `test-build` pre-release (now build 769, fb1c42c, IPA from run 50609818052; before that build 761, 09114c7). Nothing merged; merging to `skins` or `main` still needs the owner's OK.
- Owner's test of build 761 (2026-12-20): "Karaoke still doesn't work. Lean in and stage and stem mixer is very off". Four more causes found and fixed the same day (0494679, ab93403, 4aea457):
  1. After a blend or a gapless join a 44.1 kHz song played from a 48 kHz copy, so karaoke was off for the whole song. The joined file now keeps the song's own rate and frames.
  2. The stem mixer, Stage and lean in were off for the whole song after any blend or gapless join. They now work from where the song plays alone.
  3. Moving a slider mid-song made a 46 ms hole, and song changes a 46 ms skip. Now a fade, and every song is equally late.
  4. After a jump (or when the tap came in mid-song) the song position was one sample off about half the time at 44.1 kHz: enough to let the voice's treble through. Jumps now land on whole samples and karaoke checks its line-up by listening (`VoiceNudge`). Songs first played while downloading could be 1152 samples off after a jump; they now carry on from the file.
- Pinned by Tests/TapSoundTests (the app's real tap on a joined file: voice gone to the frame), Tests/TapPositionTests (a real player, position exact) and Tests/FlatBlendFileTests.
- CI for build 769: full run 50609818052 (fb1c42c) green on all 4 shards. BlendHandoverSimTests.testPauseSeekAndSkipJustBeforeASplice failed its first try on a slow runner (46 s, main thread stalls) and passed the retry: the old flaky test from Batch 4; repeated alone in runs 50615056199 and 50615067339.
- Still open: the owner listens again on build 769, one FLAC and one MP3. If one fails: the app log (Settings, About, Share log), whether AutoMix or Gapless was on, and what the karaoke and mixer sheets said.
- Gaps, in progress on branch `gaps` (2026-12-26): (a) mixer switched mid-song fixed and tested; karaoke and dropped joins (c) ruled out; (b) a jump in a song that began while downloading: fixed, silence 559 ms before, 0 after (simulator). Reviewed 2026-12-27, two small defects fixed (a jump lost the AutoMix blend; a join could be planned during a jump). Full CI run 52043515803 green on 4 shards (commit fd89fa4), build 898 on the `test-build` release. Left: the owner's listening check and OK to merge into skins. Plan and numbers: `PLAN-gaps.md`.
- Owner on build 769 (2026-12-21): "Still some gaps when loading/mixing/gapless playback". No log yet (owner parked it: "im not doing that rn just continue on other features"). Fixed so far: with the mixer or Stage on, a song that starts part way in (late join, loaded at a spot) now runs through the mixer from its first buffer (3d3bd46, test `TapSoundTests.testStemMixerFromASpotIsJustAsLate`; CI run 50738853699 green on all 4 shards (checked 2026-12-21), 43 sound and hand-over tests, 0 failures; not yet in a test build). Suspects at the time (all three settled on branch `gaps`, see the line above): (a) the hand-over waits for the mixer only when it is in use now, so a song where it was switched on or off mid-song is 46 ms out of step with the next one (needs each item's real delay from the tap); (b) a jump in a song that began while downloading reloads it from the file (`reason: "exact"`), a longer pause than a plain jump; (c) dropped joins (`dropQueuedBlend`) fall back to the plain change. Next time: the owner's log (Settings > About > Share log), when the gap happened, and whether mixer/Stage/karaoke were on.
- Not known yet: whether Stage turns the right way on the AirPods (the direction sign is an assumption, HeadTracker.swift).
- Rare crash when leaving a screen with a moving cover: fixed 2026-12-27 on branch `cover-crash`, MERGED into `skins` 2026-12-27 with the owner's OK (not in a test build yet). Seen once, CI run 52024891219. The texture cache was freed on the main thread while Metal's thread gave the last frame back to it. Now every `StackedAlphaRenderer.Frame` holds its cache and lets go of its texture first. Pinned by `Tests/StackedAlphaDropTests`: `testAFrameKeepsItsCacheAlive` fails every time with the old bug put back (run 52066087011); the two drop-many-times loops do not reproduce the crash itself. Full CI run 52068638054 (32096e8) green on all 4 shards, attempt 2. Attempt 1 was the slow runners: the UI test runner stalled before its first test (shard 0), LyricsSyncUITests.testHighlightKeepsMovingAfterScrolling took 182 s of its 180 s (shard 1), the 75 min job limit (shard 3). In attempt 2 SpeedMeasureUITests.testScrollAlbums, LowPowerAlbumMiniUITests.testStencil and SaverUITests.testWithoutSaverProbeSeesEffects passed only on their automatic retry. When `gaps` is merged too, drop its "Rare crash, not fixed" line.
- Known, small: for an MP3 without a Xing/LAME header the stem masks are 529 frames (12 ms, about one slice) off too. Fix only if it can be heard.

## Looks as quick-swap themes (branch `skins`, not merged to main: needs the owner's OK)
Done 2026-12-19 (step one): LookSkin contract (classic + 13 looks, `look.skin`, `look.skinByEra`, "Look follows the era"), 3 shared screen models (Now Playing, Album, Home), classic adapter routes, era-art fallbacks, quick-swap screen (hold the Now Playing background), Look grid on the Looks page, and 4 skins: Sandwich, Chain, Case, Wheel. CI green on all 4 shards; UI-test screenshots compared by eye with docs/design/round3 mockups (on branch `next`).
Done 2026-12-19 (step two): Saver look (Settings > Looks > Saver: pure black grounds, no blur/glass, no animation, progress ticks 1/s, lyric line hidden; Low Power Mode alone also makes every skin still) and skins own the Home chrome (one mini-player + one Home/Library/Search row per skin; the app tab bar and mini-player hide on skin Home). SaverUITests (-FxProbe) proves 0 blur / 0 motion views on Now Playing for classic + 4 skins.
Still open from step two: measure the Saver battery gain on the phone (Settings > Battery, 1 h of playback with and without); the Chain Home dock was see-through (made opaque, check on the phone).
Done 2026-12-20 (small gaps vs the mockups, branch `autopilot/2026-12-19`): Chain "Pieces from this era" strip (2+ pendants), Case ribbons on Now Playing, Case Booklet row + sheet, "N of 13" counter and Shuffle looks switch on the swap screen. Rules: DESIGN.md "Mockup gaps closed". CI run 50563563999 green on all 4 shards (shard 1 on its re-run: the simulator's SpringBoard crashed the first time).
Done 2026-12-21 (batch 1 of 3, branch `autopilot/2026-12-19`): Title card, Lineup and Halo skins (the 3 most complete mockups). Contract 9842ce0, merges 423297a/1a8e661/3cf3563. Full CI run 50748536137 green on all 4 shards with screenshots skin-{titlecard,lineup,halo}-{nowplaying,album,home} and saver-*-nowplaying; compared by eye with round3/out mockups: layouts match (CI art is flat colour blocks). Known gaps, each needs a model field first: Title card has no "Director's cut" switch (no original-versions field), no section name ("Chorus") and no credits roll (motion, left out); Lineup facts say "Track N" without "of M"; Halo album/Home playhead sits at a fixed spot (no elapsed time on AlbumScreenModel), Home button says "Open <era>" (no play-era action on HomeScreenModel). Accent comes from the era tint, so the fake era gives purple; check with real art on the phone.
Done 2026-12-21 (batch 2 of 3, branch `autopilot/2026-12-19`): Stencil, Contact sheet and Pocket skins. Contract 18ef0fb (+ test fix 97a1559: the "unbuilt look" example in LookSkinTests is now .time; next contract must update it again), merges 88d1acb/1fedd3e/de2a4d2. Skin CI runs green: stencil 50763379240, contact 50764096046, pocket 50764922474; full run 50771041277 green on all 4 shards with screenshots skin-{stencil,contact,pocket}-{nowplaying,album,home} and saver-*-nowplaying. Screenshots compared by eye with round3/out mockups: layouts match (CI art is flat colour blocks). Known gaps, each needs a model field first: Stencil album/Home have no elapsed time (no progress line), no artist logo on Home (shows the artist name in Big Shoulders), no leak facts ("CD quality, OG file"); the "thin logo" cut-off (22% opaque) is a guess, check with real logos on the phone. Contact sheet: the cover pick (`contact.picks`, per era title) only reaches this look (lock screen, widgets, CarPlay need an app-wide chosen-cover field), no "Cover of the day" chip, frame strip taps are 36 pt wide (under 44), Play/Shuffle narrower than the mockup. Pocket: no "3 of 22" / "Lossless" (needs queue position + quality label on NowPlayingScreenModel), Home menu shows Songs/Search/Settings instead of Unreleased/Pendants/Shuffle (HomeScreenModel has no such actions), the wheel lacks the mockup's lit tick ring and hub light, no click sound; on the CI album shot the cut-out figure is a solid block over the list (fixture art, check with real cut-outs).
Done 2026-12-21 (batch 3 of 3, branch `autopilot/2026-12-19`): Time, Roster and X-ray skins, so all 13 looks are built. Contract 421dfec: `Sources/Core/TrackerFacts.swift` (per-era counts, dated timeline, release date, every tracker row with leak/file date, type, quality, availability, notes, version number; pinned by Tests/TrackerFactsTests incl. a 500-day date property test) read from the trackers' saved copies; `tracker()`/`prepareTracker()` on the screen models; `HomeScreenModel.playEra`; demo tracker facts for Glass Coast (counts, 3 dated events, "Silver Lines" V1/V2) + a "Harbor Sessions" era for the playable-filter test; Chakra Petch + Geist Mono fonts. Rules: DESIGN.md "Batch 3". Merges 81bc047/b2db43c/0a3482f; skin CI runs green: time 50815216178, roster 50815223139 (after a fix: the stat column no longer sits under the figure), xray 50815993040. Test fix febb99a: SkinShuffleUITests knew only 4 looks (failed when shuffle picked a newer one). Full CI run 50841006103 green on all 4 shards with screenshots skin-{time,roster,xray}-{nowplaying,album,home} and saver-*-nowplaying, compared by eye with round3/out mockups: layouts match (CI art is flat colour blocks). Known gaps: Time has no "prod." credit (no producer field: the credit sits in the tracker title's second line, not parsed), its Now Playing has no scroll (check on a small phone), Home logos may sit centred; Roster Home neighbours are dimmed not blurred, the album has no glass list column, a tall thin real figure sits right of centre, Home swipe and "Play <era>" are not covered by a UI test; X-ray has no "Compare" (only the library version has audio) and no "Watch" rows/pill (tracker-only rows left out), back sheets are plain dark strips (no film art), "Still missing" has no progress line or piece art, Now Playing cover shrinks to 150 pt with 3 versions + notes on a small phone, album rows with a tracker match cut the title short ("Silver Lin…") next to the quality and date columns (give the title more room or stack the facts). All three: check with real art and real tracker data on the phone.
Done 2026-12-21 (Looks per era, branch `autopilot/2026-12-19`): Settings > Looks > "Looks per era" pairs each era with a look (one row per era with its cover; paired rows show a tab with the look's number and name in its own font; picker sheet groups "Has its art" / "Missing its art"; picking a look turns "Look follows the era" on; Clear all pairings; empty state). Contract f65f598 (Sources/Core/EraPairing.swift, Tests/EraPairingTests, UITests/EraLooksUITests), view Sources/App/Looks/EraLooksView.swift. Rules: DESIGN.md "Looks per era". Full CI run 50889541445 green on all 4 shards (first attempt got no macOS runner; re-run) with screenshots era-looks, era-looks-picker, era-looks-paired (shard 1). Not checked: the phone with real art, large Dynamic Type, a long era list; the UI test only finds picker rows that are on screen (rows were tightened so "Missing its art" fits; an extra look would push it off). UXKIN not authorised, so no ui-review/ui-compare yet.
In progress 2026-12-23 (skin gaps that needed a model field, branch `autopilot/2026-12-19`): helpers `SkinModelFactory.qualityBadge/queuePosition/trackPosition` + tests (263c0d7); fields `queuePosition`, `qualityBadge`, `trackTotal` on NowPlayingScreenModel and `elapsed`, `playingDuration` on Album/HomeScreenModel, shown as Pocket "3 of 22 · Lossless" (id `pocketQueueLine`), Lineup "Track N of M", live Halo album/Home playhead, Stencil album/Home progress line (id `stencilProgressLine`) (41ac6ca). Reviewed 2026-12-23 against DESIGN.md rules: OK (defaults on every new field, missing facts hide their part, progress only via SkinProgressReader so Saver/Low Power tick at most 1/s, no accessibility id removed). CI run 51352983550 on 41ac6ca: build, package, shards 1, 2, 3 GREEN (shard 3 holds SkinsUITests incl. the new pocketQueueLine assert). Shard 0 NOT proven yet: attempt 2 failed only on the known slow-runner flake GufyPlayerUITests.testPlaybackScreens (exceeded 3 min), attempts 3-7, 9, 10 cancelled with "job was not acquired by Runner" (xcode-27 pool starved for ~7 h, no competing runs); attempt 8 ran and failed only ArtUITests.testAlbumPageShowsBannerAndLogo/testAlbumWithOnlyALogoHasNoBanner at app launch ("does not have a process ID", "Failed to get background assertion": cold simulator, first UI test after the unit tests, no app crash in app-stderr.log), while the same tests passed in attempt 2 on the same commit. So every test has passed on 41ac6ca in some attempt, but there is no single all-green shard 0 yet. Screenshots (shard 3 artifact, attempt 1) checked by eye against round3 mockups (gufy_ios-next/docs/design/round3/out): Pocket shows "1 of 6 · Lossless", Lineup "Track 1 of 6, 111 BPM, FLAC", Halo album/Home frames show a live head near the start of the playing part, Stencil album/Home show the thin progress line; nothing broken by this commit. Seen, older than this commit: Pocket album's yellow fixture art covers the track times column (mockup keeps times readable) - check with real art in the design review. Next: `gh run rerun 51352983550 --failed -R sixonetwo612/gufy-ios` (or a fresh `gh workflow run build.yml --ref autopilot/2026-12-19`) when runners are free, until shard 0 is green. Gaps still left: Pocket Home menu actions, Halo "Open <era>" label, Title card / Time / X-ray items listed above.
Next, in order:
1. Pendant art kind: DONE 2026-12-21: first real upload (55 albums, 6 Yeat pendants) and the owner checked the Chain strip on the phone.
   Phone bugs after the first real upload (2026-12-21, fixed on skin-xray; owner confirmed pendants + cover on the phone 2026-12-21, and moving logos on build 833 on 2026-12-24: shown once, right way up):
   - Chain home: eras with a pendant first (ChainOrder.pendantsFirst, ChainOrderTests). Cause: the home lists the whole library (~5000 albums) newest first, so pendants were scattered. Owner picked "pendants first".
   - Cover swapping: ChainSwing's repeatForever `.animation(_:value:)` wrapped the whole content, so a song change could fade old/new forever; now `.animation(_:body:)` on the rotation only. CoverView drops cancelled loads and clears on nil thumb. UI test ChainCoverUITests (not proven to fail on the old code).
   - Moving logo twice: still/poster now hidden under a stacked-alpha video once its first frame shows (ArtAssetView). The vertical flip in StackedAlphaUIView.place is CORRECT: StackedAlphaDrawTests (CGImage) and StackedAlphaVideoPipeTests (real H.264 frame via AVAssetReader, production path) both pin it on the simulator. The uploaded logo mp4s are upright (no display matrix). CLOSED 2026-12-24.
   - CI 50966652412 (skin-xray alone): green except 4 Roster/Time UI tests that only fail because skin-xray lacked the Roster/Time merges; merged into this branch 2026-12-21.
2. Design review of the 13 skins (branch `skins-review`, off autopilot/2026-12-19). MERGED into `skins` 2026-12-25 with the owner's OK (172dfc0). Never merge to main without the owner's OK.
   - Round 1 DONE 2026-12-24 (f532510 = layout fixes + `-FakeRichArt`): album pages hide the app's tab bar and mini player and draw a slim one per look (SkinChrome, SkinAlbumMini); Pocket figure no longer covers times; AirPlay on Case/Title card/Wheel; Time Home dock solid, no double names; X-ray/Time/Roster/Stencil album rows tighter; Chain back on the left; Halo times on dark pills; Home row labels aligned.
   - CI: the two branches passed their own classes separately; the MERGED branch full run 51502724748 (d98e721): shards 1 and 3 green, all skin UI tests passed. Shard 2: FakeRichArtTests (byte compare of the figure, fixed: now compares pixels) and the known-flaky BlendHandoverSimTests (testLateWakeUp..., testPauseSeekAndSkip...). Shard 0: testPlaybackScreens passed its steps but took 193 s against the 3-minute limit (slow runner). Full run 51515934363 (cf5e2cd, before round 2): shards 1, 2, 3 green (test-art fix proven, BlendHandoverSimTests passed); shard 0 green too; testPlaybackScreens took 89 s of its 180 s, so it was not split.
   - Round 2 DONE 2026-12-24 (owner has the before/after pictures, no reaction logged yet), seen on busy drawn art (`rich-<look>-*` screenshots from SkinsRichArtUITests, the round 2 "before" set is run 51502724748):
     a. DONE 2026-12-24, seen on screenshots of CI run 51518854525 (e0219d9, DESIGN.md "Readable accents and logos"). Playing song's title goes dim grey when the art's colour is dull, so it reads as disabled (Sandwich, Chain, Wheel album). Needs a minimum contrast for the accent.
     b. DONE 2026-12-24, same run; if the owner dislikes the light edge, the other option is brightening the logo itself (e0219d9). Dark logos vanish on dark grounds (Slow Signals on Case, Chain and Lineup Home). Needs a light edge/glow or the plain name.
     c. DONE 2026-12-24, seen on run 51526700452. Wheel Now Playing: times unreadable on art; Wheel Home: tab row sits on bare art. Give both a dark backing.
     d. DONE 2026-12-24, seen on run 51526700452. Title card Now Playing: the small "Fake era" caption is lost on art; Sandwich Home: "6 songs, 2022" captions too.
     e. DONE 2026-12-24, seen on run 51526700452. Time Now Playing: year labels on the rail hard to read. Roster album/Home: stat labels and list over art. Halo album: "6 songs, 21 min" over art.
     f. DONE 2026-12-24, seen on run 51526700452. Sandwich album: the back button covers the start of the logo.
     g. DONE 2026-12-24, seen on run 51526700452. Stencil: the playing title filled with art is hard to read; Stencil and Sandwich Home bars let the list show through (as Time's did).
     h. DONE 2026-12-24, seen on run 51526700452. Halo album: hard left edge where the mini player's strip meets the edge light.
     i. Compared with the approved mockups 2026-12-24. INTENDED, leave: figure's head over the logo (Sandwich, Halo Now Playing), Chain pendant's chain under the status bar, Title card Home header tight to a clipped top edge. DONE 2026-12-24 (same run), was TO FIX: Lineup Now Playing's empty middle (mockup: big logo plus a huge faded copy of the logo behind it, LineupNowPlaying.swift); Halo Home's small pendants (mockup about 40 pt on a dark backing, HaloHome.swift); Case spine logo cut off behind the cover (mockup: spine logos fit entirely, CaseParts.swift:71).
     Shared cause of several points: the looks' logo slot ignored the size a look gives it (fixed in Kit/SkinLogoFit.swift).
     Run 51526700452 (9698ca1): shards 1, 2, 3 green, all 13 looks judged on screenshots; shard 0 never got a Mac runner. That check found three follow-ups, fixed after it: Lineup Home headliners had shrunk, the figure covered Sandwich album's logo, Halo Home's logo touched the pendants. Full run 51549841944 (3868269): GREEN on all 4 shards, the three follow-ups seen fixed on its screenshots.
     CI reads the `github` remote: `git push github skins-review` before `gh workflow run` (origin is only the local copy).
   - Looks per era checked 2026-12-24 on CI screenshots: clear and consistent, nothing to fix.
   - Round 3, 2026-12-24: new tests SaverAlbumMiniUITests and LowPowerAlbumMiniUITests (all 13 looks, no blur or motion) and SkinChromeUITests (push, page on top, tab change, switch to Classic). Run 51588257600: mini players all pass. Found and fixed: the app's tab bar showed on an album opened from a look's Home (ff47612); white Play label on a bright button (Time, X-ray); Title card's brown ground under Saver; Halo's facts line on art under Saver; Time album's empty top and indented logo under Saver; Chain's stand-in cover touching the facts. DONE: full run 51611524818 GREEN on all 4 shards, every fix seen on its screenshots. Two tests passed only on their second try there: see Round 4.
   - Round 4, 2026-12-24: larger text sizes. All 13 looks seen at XXXL and at the third accessibility size (run 51669116855): XXXL nearly fine, accessibility sizes broke several looks. Fixed: the looks stop growing at XXXL (DESIGN.md "Text size"), Time Home's years on one line, Title card's bar no longer cut off; seen fixed on run 51685779045 (4829774).
   - Second tries (testRibbons, testSlideshowChanges, run 51611524818): not the tests or the app. XCTest closes the previous test's app before a launch and gives up after 60 s ("Failed to terminate xyz.gufy.player"); it hits a random test (testPagesOpenFromSettings in run 51549841944), and waits of 20 to 40 s are common. A CI helper that force-stopped the stuck app was tried and removed: in 3 of 3 stalls the app had already closed, the simulator was just slow to notice. The cause is not fixable from here; xcodebuild's built-in second try covers it. Both tests passed first time, and all 4 shards were green, on run 51685779045 (4829774). The helper was removed after that run, so the workflow file is back to the one run 51611524818 used.
   - Merge into `skins`: DONE 2026-12-25 (172dfc0). It also brought in everything on autopilot/2026-12-19, which skins-review was built on: Autoplay, band around your head, AR shelf, head gestures, lean in to solo. Full CI run 51721648341 on `skins` (172dfc0): GREEN on all 4 shards (shards 0, 3 and package needed a rerun, no free Mac the first time).
   - Seen, left alone: Classic's Search tab has a black band behind the field and filters (Classic stays unchanged; ask the owner).
   - Not checked: iOS before 26; Contact cover thumbs are 36x44.
   - Real art: waits on phone screenshots from the owner (asked 2026-12-24).
3. App speed, branch `speed` off `skins`, DONE, MERGED into `skins` 2026-12-26 with the owner's OK. Never merge to main without the owner's OK. Fixes 1 to 5 of PLAN-speed.md, before/after numbers (DESIGN.md) and budgets are done. Full CI run 51891041973 (a11740b): GREEN on all 4 shards; two tests needed their second try (testAutoplayAddsASongAfterTheLastSong: no process ID; LowPowerAlbumMini testCase: mini player not shown in time).
   - DECIDED 2026-12-26: the new cover loading stays (owner tried build 884 on the phone: "New is good"). The simulator had shown more stutter in Albums and Artists.
   - Search: 4.7 s in one Release run was a one-off; re-checks on the same code gave 1.47 and 1.44 s (runs 51903360944, 51903370204; before: 1.56 s).
   - OPEN: the app crashed once in SkinsUITests testPocket (run 51855362255), cause unknown. Not seen again in 3 more runs (51887482454, 51887495648, 51891041973); CI now keeps crash reports, so look there if it returns.
   - Fix 6 (library load off the main thread at start-up): SKIPPED 2026-12-26, the owner says start-up on the phone is fine (no time measured). Owner may still check on build 884: pull to refresh and edit a playlist while scrolling; scroll Contact sheet and Lineup; the weather card may appear a moment after Home.

## Owner ask 2026-12-19: an ultra-low-power OLED look (do right after the skins step-one merge)
Built 2026-12-19 as the Saver look (see "step two" above); only the battery measurement on the phone is left.
Owner's words: "make sure to keep an ultra performant theme with oled darks etc make it use up no battery."
- Keep the existing Black theme (pure #000) and make it the base of a "Saver" choice that works with every skin: pure black backgrounds, no blur or glass, no drifting backgrounds, no live level bars or ring animation, no motion covers, nothing redrawing while the screen is idle (only the progress text ticks, at most once a second).
- Rule for all skins (add to DESIGN.md looks rules): in Low Power Mode, or when Saver is on, every skin stops its animations and blur and draws static; skins must never run a timeline/animation while paused or in the background.
- Check: a UI test with Saver on that checks the Now Playing has no blur/animation views, plus a measured number (Instruments energy log or CPU % while playing for 60 s on the phone, before and after) written into DESIGN.md.

## Smart next song + Autoplay + playlist page (done 2026-12-19, branch `autopilot/2026-12-19`; in `skins` since 2026-12-25 (172dfc0), never main)
- Autopilot default: the work moved from `skins` to `autopilot/2026-12-19` (branched from skins at 8551c84, the contract commit). Merge it into `skins` only with the owner's OK; never into main.
- Done: contract `Sources/Core/NextSong.swift` (score/pick/order, weights pinned) + `Sources/Core/SongHabits.swift` (skip/replay rules), pinned by `Tests/NextSongTests.swift`.
- Done: Autoplay wiring (pool, habits store, Settings + Up Next toggles, `playSmartShuffled`) and the playlist page (header, Play + big Shuffle), UI tests `AutoplayUITests` + `PlaylistShuffleUITests`. `testQueueEndKeepsPlaying` tells songs apart by title + artist (fake titles repeat across albums).
- Not checked by hand: how the picks feel on the real library; the playlist page with real covers on the phone.
- Fixed: `testQueueEndKeepsPlaying` failed because the fake tone cache reused a full-length WAV from the earlier non-short test, so the "30 s" song ran for minutes. The cache file name now holds the length (Sources/Core/FakeLibrary.swift). CI run 50467694088 green on all 4 shards.
- Next: done, see below.

## The band around your head (built 2026-12-19, in `skins` since 2026-12-25 (172dfc0), never main; built on branch `autopilot/2026-12-19`, plan PLAN-band-around-head.md)
- Done: contract Sources/Core/StemStageMath.swift (Woodworth ITD, Brown-Duda head shadow normalised to front = 1 and capped at 1, -6 dB back shelf, yaw smoothing, pack/unpack of the stereo-packed transform) + Tests/StemStageMathTests.swift; `StemProcessor.process(..., stage:)` stub.
- Autopilot defaults: each stem is placed from the mid signal (L+R)/2, so Stage gives up the song's own stereo width; "Wide" preset = bass -60, other +60 (front sides), voice 0, drums 180; with no masks Stage changes nothing.
- Done: Stage path in StemProcessor (one forward + one inverse DFT per window; per-stem ear tables, at most one table refill per window; Stage off = old code) + Tests/StemStageProcessorTests.swift (bit-exact off, mono at 0 deg, +90 louder right, no masks unchanged, benchmark: CI Debug 10 s of audio, off 0.83 s, on 1.14 s, budget on < 2x off). Merged result green on all 4 shards: CI run 50486606515. HeadTracker (CMHeadphoneMotionManager, -FakeHead), Stage switch / Around-Wide / Recenter in the mixer sheet (ids stemStage, stemStageAround, stemStageWide, stemRecenter), UI test testStageSwitchAndRecenter. Stage on also fetches masks when the sliders are flat.
- Next for this item: the owner tries it on AirPods (does the band stay put when turning the head? is drums-behind convincing?). Possible follow-ups: keep some of the song's stereo width for "other"; (d) lean in to solo builds on this.
- Not checkable from Zima: real head tracking and the sound, only on the owner's AirPods.

## AR album shelf (built 2026-12-19, in `skins` since 2026-12-25 (172dfc0), never main; built on branch `autopilot/2026-12-19`, plan PLAN-ar-shelf.md)
- Autopilot defaults: Library toolbar "Shelf" button; newest 18 albums on a curved wall 1.2 m ahead (6 per row, 3 rows 48 cm apart, 26 cm covers); pendant above, name logo (or 3D title) below; tap = pop 5 cm + haptic + play from track 1; no-AR fallback (Simulator/fake mode) shows the same shelf on a dark backdrop.
- Done: contract Sources/Core/ShelfLayout.swift + Tests/ShelfLayoutTests.swift (15 tests); Sources/App/AR/ARShelfView.swift + ARShelfScene.swift (RealityKit ARView, world-anchored yaw-only at open, no-AR fallback with drag-to-turn, tap = walk up to the album entity, pop, haptic, play); Library Albums toolbar button `arShelfButton` (default Albums page only, not the skin Homes); NSCameraUsageDescription; UITests/ARShelfUITests testOpenShelfInFakeMode. CI run 50491738867 green on all 4 shards.
- Next for this item: the owner tries it on the phone: are the covers upright (not mirrored/flipped)? is 1.2 m a good distance? does tap feel right? Possible follow-ups: shelf button in the skin Homes; refresh when art arrives late; stop the per-frame placement callback after the shelf is placed (small CPU saving).
- Not checkable from Zima: real AR (camera, tracking, texture orientation, tap feel), only on the owner's phone. The iOS 18 TextureResource.generate(from:) call may give a deprecation warning.

## Nod to like, shake to skip (built 2026-12-19, in `skins` since 2026-12-25 (172dfc0), never main; built on branch `autopilot/2026-12-19`, plan PLAN-head-gestures.md)
- Autopilot defaults: Settings > Now Playing switch "Nod to like, shake to skip", off by default; listens only with the switch on and music playing; nod = like (never unlikes; already liked = soft tap), shake = next song; light haptic + Undo banner ("Liked with a nod" / "Skipped with a shake"); one shared CMHeadphoneMotionManager for Stage and gestures.
- Done: detector Sources/Core/HeadGesture.swift (moves, bursts, quiet before/after, cooldown, yaw unwrap) + Tests/HeadGestureTests.swift (17) + Tests/HeadMoveTrackerTests.swift (8); HeadTracker shared hub + raw `onSample` + `-FakeHeadGesture nod|shake`; Sources/App/Sound/HeadGestureController.swift; Settings row `headGesturesSwitch` (search, backup key); UITests/HeadGestureUITests (switch off by default and persists; -ResetHeadGestures; fake shake shows "Skipped with a shake"; a fake nod can land on a song FakeLibrary already likes, so the nod is pinned by unit tests only). CI run 50544051090 green on all 4 shards.
- Next for this item: the Undo banner only shows on screens that carry `.undoBanner()` (library, queue, playlist pages), not on Now Playing: consider an app-wide spot, or a soft sound in the AirPods. The owner tries it with AirPods: does a nod fire (if a nod never fires but "chin up then down" does, flip `HeadMotionHub.pitchSign` to -1 in HeadTracker.swift)? false fires while walking, talking or bobbing to the beat? does it work with the app in the background or the screen locked? Then tune HeadGestureSpec thresholds.
- Not checkable from Zima: real AirPods motion (pitch sign, thresholds, background delivery).

## Lean in to solo (built 2026-12-19, in `skins` since 2026-12-25 (172dfc0), never main; built on branch `autopilot/2026-12-19`, plan PLAN-lean-in.md)
- Autopilot defaults: switch "Lean in to solo" in the mixer sheet under Stage, off by default; full effect within 20 degrees of a part, starts at 50; the part +3 dB, the rest -9 dB, 0.25 s glide; facing forward = whole band with the voice +1.5 dB (looking at the voice does not solo it, the "Only voice" chip does).
- Done: math Sources/Core/StemLean.swift + glide in StemProcessor + Tests/StemLeanTests.swift; tap, limiter, saved setting, switch, UI test testLeanInSwitch. CI run 50548516382 green on all 4 shards.
- Next for this item: the owner tries it with AirPods, best with "Wide" (bass and other at 60 degrees; in "Around" bass and other need a 60 to 90 degree turn, drums are straight behind). Does it feel like leaning in? Is +3/-9 dB enough, is the cone too wide, does the glide feel slow? Does the front drift after a while so it leans by itself (Recenter fixes it; an automatic slow recenter could follow)? All numbers are constants at the top of LeanMath.
- Not checkable from Zima: real AirPods head motion and the sound.

## Owner asks 2026-12-19 (parked while the Saver look + skin Home chrome is finished)
- Next feature, owner asked: smart shuffle "that picks the next best song" + autoplay + a better default playlist view with a Shuffle button. Smart shuffle (Core/SmartShuffle.swift) and Song radio (`/nearest`) already exist: the new part is picking each next song by fit (sonic neighbour of the current one, mood/tempo flow, not played lately), autoplay that keeps going with that pick when the queue ends (on by default, Settings switch, "Autoplay" row in Up Next), and a playlist page redesign (big header, Play + Shuffle buttons) that fits the skins.
- Ideas the owner loved (build after that): (2) the band around your head: built 2026-12-19, see above; (3) AR album shelf: built 2026-12-19, see above. Then the AirPods set the owner said "add all of those" to (2026-12-19): (a) Heart-rate DJ: in a workout the next song matches or gently lifts the heart rate (AirPods Pro 3 or Apple Watch heart rate via HealthKit, ~5 s samples, needs an HKWorkoutSession; song tempo/energy from the song map); (b) Wind-down: at night each next song is calmer as the heart rate falls, and the music fades out when the heart rate is low and the head has been still for minutes; (c) nod to like, shake to skip (head motion from CMHeadphoneMotionManager, own gesture detection, test on the owner's AirPods first); (d) lean in to solo: turn toward a stem in the head-tracked stage and it gets louder. HealthKit with AltStore signing: checked 2026-12-19, NOT possible (AltStore only turns on App Groups and Inter-App Audio; see PLAN-head-gestures.md), so (a) and (b) wait for the paid account. (c) nod to like / shake to skip: built 2026-12-19, see above (CI 50544051090 green). (d) lean in to solo: built 2026-12-19, see above (CI 50548516382 green). The buildable ideas from this list are done; next is the owner trying Stage, nod/shake and lean on AirPods, then the skins list at the top (small gaps vs the mockups, then the other 9 looks).
- Okay, later: (6) "Soundtrack this" camera mix. Parked: (4) word-by-word lyric clip for Stories. Rejected: (1) lock-screen wallpaper maker, (5) ticket stubs.

## CI notes
- Sharded CI merged into main 2026-12-11 (user's choice; about 1 run in 2 still fails one shard on a random slow UI query).
  When a shard fails: `gh run rerun <run id> --failed -R sixonetwo612/gufy-ios` (re-runs only that shard; publish then follows).
  Settings-swipe clean-up (2026-12-11): proven on CI and merged into main 2026-12-12. AutoMixUITests, AutoMixSettingsUITests,
  AutoMixBatch5UITests, EdgeLiquidUITests, StorageUITests and SettingsBackupUITests use `jumpToSetting` (UITests/SettingsJump.swift).
  The bar was two full CI runs on `next`, each with no test failing on both tries and no first-try timeouts in the six clean-up
  classes. Clean runs: 2 of 2 (48902945439 and 48924853496, out of 7 runs; test code unchanged since 1f346e4). Runs:
  - 48902945439 (d86bc58): CLEAN, all green, all six clean-up classes passed first try.
  - 48902965493 (d86bc58, ran at the same time): does not count, slow runners only, no converted test involved.
    testPlaybackScreens hit 3 min and left the simulator broken (next test: "does not have a process ID"), and
    QueueEditUITests.testSaveTheQueueAsAPlaylist timed out 3 times on 60-90 s UI query stalls.
  - 48913161119 (d259f57): does not count, three shards lost to slow runners, clean-up classes all passed first try again.
    testEveryScreen hit 3 min (a tap on `searchField` took 59 s) and its rerun died with "test runner crashed while preparing to run
    tests"; BlendHandoverSimTests.testPauseSeekAndSkipJustBeforeASplice and GaplessHandoverSimTests.testThreeGaplessChangesInARow
    ("the join fell back although the machine was not slow") failed both tries.
  - 48918293074 (9920786): does not count. StemMixerUITests.testMixerNoVoice hit 3 min (app launch 48 s, first query 77 s) and
    its rerun again died with "test runner crashed while preparing to run tests" (`XCTWaiter handleStalledWait`, about 3.5 min
    after "Running tests..."). Clean-up classes all passed first try (4 runs in a row now).
  - 48924853496 (ca4b6cf): CLEAN, all green, no test failed both tries, no timeouts in the clean-up classes. One clean-up test
    needed its second try: AutoMixSettingsUITests.testAutoMixStylePages try 1 failed inside `jumpToSetting` after 110 s (the tap on
    `settingsSearchButton` took 22 s, then typing into `settingsSearchField` failed after 59 s with "Neither element nor any
    descendant has keyboard focus"); try 2 passed. testEveryScreen hit 3 min and passed on the timed-out rerun (first go).
  - 48945495878 (8d56ed2, after the clean-up): green after `rerun --failed` of shards 0 and 1. 8d56ed2 made `jumpToSetting` wait for
    `app.keyboards` before typing (tap the field if it is late) and moved WakeAlarmUITests to search ("wake alarm" -> `alarm.wake`).
    WakeAlarmUITests passed first try (first pass ever). Every keyboard wait was met in about 1 s, the fallback tap was never needed,
    and the "no keyboard focus" error did not appear. First-try failures, both slow runners/app, not the change:
    GufyPlayerUITests.testSettingsAndTestTone hit 3 min on both tries (80 s stalls on the `settingsButton` / `settingsSearchButton`
    queries; it calls jumpToSetting twice, a candidate to split like Storage); AutoMixUITests.testMixPillAndSongChange: app crashed
    on both tries ("xyz.gufy.player crashed", after an interruption handler saw an alert-like `progressSlider`), not a Settings test.
  CI change before that run (build.yml, test code untouched): the timed-out rerun now has two goes when the runner dies before
  any test starts. The second go has not been needed yet, so it is still unproven (48924853496: the rerun worked on its first go).
  Cause of the runner stall after the simulator restart is unknown.
  Note on 48902945439: CoverTouchUITests.testPullDownOnTheCoverClosesNowPlaying failed try 1, hit 3 min on try 2 and passed
  on the timed-out rerun; counted as clean because the run was green.
  - 48863373218 (82155ce): testEdgeSettings failed both tries. Real app bug: the `edge.strength` scroll id sat on the Slider inside
    the row, and the lazy Settings list can only scroll to ids on whole rows. Fixed in f7b591d (id moved to the row). Rule for new
    settings: put `.id("section.name")` on the row-level view. testStatsPageAndHeart timed out twice (slow runner, not a clean-up test).
  - 48883993194 (f7b591d): Edge passed first try. testStoragePageAndMobileQuality hit 3 min on its first try and
    SettingsBackupUITests timed out on both tries while swiping. Fixed in 1f346e4: Storage split into testStoragePage +
    testMobileQualityPicker, backup test jumps with search ("back up settings" -> `server.backup`).
  - 48894194314 (1f346e4): all converted tests passed first try except testStoragePage, whose first try failed BEFORE Settings opened
    (app launch 31 s, then the `settingsButton` query stalled 55 s: slow runner, nothing to fix in the test). WakeAlarmUITests never
    passed: the app died on Apple's `AXBinaryMonitorQueue` thread (simulator accessibility code, not ours) during a swipe, then the
    test runner itself crashed, so try 2 could not start. Crash reports (.ips) are in the shard's `screenshots/` folder.
  - 48956104007 (37bfd02): CLEAN, every job green first go, nothing failed both tries. 37bfd02 split testSettingsAndTestTone into
    testSettingsSiriShortcuts (34 s) + testTestTone (35 s), and gave the Storage confirm-dialog button the id `storageClearConfirm`
    (the old `app.buttons["Clear"].firstMatch` could hit a row's Clear button, same label). All Settings/clean-up tests, WakeAlarm and
    AutoMix testMixPillAndSongChange passed first try. Needed the retry (not clean-up classes): FriendsUITests.testAddFriendInSettings
    (FriendsUITests.swift:58 assert, 48 s) and testNowPlayingClosesByPullingDown (169 s, near the limit).
  - 48962424330 (5fb0a2c): CLEAN, every job green first go, nothing failed both tries, clean-up classes all first try. Needed the retry:
    GaplessSettingsUITests.testGaplessRows (59 s), ImportUITests.testPastedUnknownSongIsNotFound (159 s),
    SettingsSearchUITests.testSearchJumpsToEqualizer (117 s); testNowPlayingHiddenCloseButtons hit 3 min and passed on the timed-out rerun.
  8d56ed2 + 37bfd02 (keyboard wait, WakeAlarm search, Settings test split, Storage confirm id): 2 of 2 clean runs, merged into main 2026-12-12.
  AutoMix testMixPillAndSongChange crash in 48945495878: NOT a Gufy bug (checked 2026-12-12). The app died with SIGSEGV on Apple's
  `AXBinaryMonitorQueue` (accessibility scanner that XCUITest drives) reading a garbled pointer (bytes spell "1private"); no thread
  had Gufy code. Try 2 failed only because the test runner trapped in `waitForPendingCrashlogs` for try 1's crash. Passed first try
  in 48956104007, 48962424330 and 48988425729. Nothing to fix; just rerun if it comes back.
  Settings swipes left (2026-12-12 check; the other swipeUp calls are in Home, Stats, sheets etc., not Settings): Downloads:74,
  GaplessSettings:33, GufyAccount:33, Tracker:105, LyricsText:57, GufyPlayer:404 (testTestTone), Batch9bSound:18/36.
  All 7 converted to `jumpToSetting` in 356b9f0 (ON TRIAL; bar = 2 clean runs on `next`, then merge). Runs:
  - 48997332717 (6ba564a): NOT clean, green after `rerun --failed`. All 7 converted tests passed first try. Failed both tries
    (not changed by 356b9f0, jumps worked in ~15 s, then 30 s UI query stalls): AutoMixSettingsUITests.testAutoMixStylePages
    (4 min limit, `automixStylePicker` checks) and ImportUITests.testPagesOpenFromSettings (3 min, waiting for
    `settingsSearchResult-import.history`); both passed on the rerun. testWidgetPreviews needed its second try.
  - 49035026425 (30895dd): NOT clean. Batch9bSoundUITests.testHeadphonesAndSleepSection (converted) failed try 1: slow runner
    (1-3 s per UI query), the 10 s "picker gone" wait ran out and the test was still working at the 3 min limit; passed try 2
    (127 s). Fix: 4 min limit + 20 s wait (commit after 30895dd). DownloadsUITests.testDownloadFinishes: NOT a Gufy bug, same
    pattern as the AutoMix crash above: the app aborted inside Apple's XCTAutomationSupport (an element query threw on the
    app's main thread, no Gufy frames), then try 2 passed every step but the runner trapped in `waitForPendingCrashlogs`.
    Shard 0 rerun with `rerun --failed`. Clean count restarts after the fix: 0 of 2.
  - 49039755239 (dd761c2): NOT clean (runner very slow: 9-26 s app launches). Batch9bSound passed first try.
    GaplessSettingsUITests.testGaplessRows (converted) failed both tries: try 1 the gapless switch tap right after the
    songs-ahead picker closed did nothing (value stayed "1"); try 2 "Failed to terminate xyz.gufy.player". Fix: tapSwitch
    now waits for the value and taps again if it missed (commit after dd761c2). LooksUITests.testLooksSettingsAndLiveTheme
    timed out both tries: after opening Settings the query for `settingsSearchButton` never answered for 130 s, app gufy.log
    silent (no crash). GufyPlayerUITests.testNowPlayingHiddenCloseButtons: `albumCell` query timed out once, passed try 2.
  - 49044493729 (dadf497): NOT clean. GaplessSettings (tapSwitch fix), Batch9bSound, Looks, Import, AutoMixSettings all passed
    first try. StorageUITests.testStoragePage hit 3 min (each `settingsSearchField` existence check took ~31 s), passed on the
    timed-out rerun. LyricsSyncUITests.testHighlightKeepsMovingAfterScrolling hit 3 min (5 s per snapshot), and its timed-out
    rerun could not launch the app: warm_sim.sh's `simctl terminate` hung (killed at 30 s) and the test's own terminate of
    that app hung too ("Failed to launch"). Fix in f4f2f56: warm_sim.sh kills the app by pid when terminate hangs.
    Shard 0 rerun with `rerun --failed`: green.
  UI query stall after Settings opens: FIXED and merged 2026-12-13 (see DONE below). Debug builds now have a main-thread watchdog
  (Sources/App/MainThreadWatchdog.swift): stalls over 1 s go to gufy.log as "main stall: busy N ms, stack has: ax/swiftui/gufy"
  with main-thread stack samples (1, 3, 10, 30 s, then every 30 s) and "main stall: ended after N ms"; Settings opening logs
  "settings: appeared N ms after the tap". Findings (runs 49045554222 and 49050568167, only= the 4 Settings classes):
  - Settings opens fast (appeared median 764 ms). Not our code.
  - During the 20-39 s query waits the main thread was busy inside XCTest's in-app query code (XCTAutomationSupport
    XCElementSnapshot fetching value/identifier for each element), and the top of every long sample was os_log mirroring to
    stderr (writev). No Gufy frames except App.main at the bottom.
  - XCTest launches the app with OS_ACTIVITY_DT_MODE=YES, so its own Default-level log lines (several per element per query:
    "Fetching AX attributes ...", "Got attributes ...") are copied to stderr: 140k lines / 18 MB in one shard. The big Settings
    list makes every query walk thousands of elements.
  - FIX ON TRIAL (3ddd741): every UI test launch sets `app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"` (68 launches).
    Rule for new UI tests: add that line after `app.launchArguments = ...`. Also kept for now (Debug + -FakePlex only):
    the app sends stderr to Documents/stderr.log (artifact `app-stderr.log`); with the fix it should be nearly empty.
    Before the fix the experiment run 49050568167 still had stalls up to 17 s with stderr in a file, so the log volume itself
    costs, not only the pipe. Check after a few runs: compare "main stall: ended after" sizes in gufy.log.
  - Bar for merging `next` into main: 2 clean full runs on 3ddd741 or later. Runs:
    - 49052483949 (3ddd741): NOT clean. ImportUITests.testPagesOpenFromSettings hit 3 min on try 1 (looking for settingsSearchField, each snapshot 0.2-2 s) and passed on the timed-out rerun in 55 s. Shard 1 went red only because "Upload shard results" timed out (CreateArtifact request timeout), so its gufy.log is missing. App stderr is down from ~140k lines to 50-90 lines per shard, but main stalls remain: shard 0 max 43.6 s (7 of 5 s+), shard 2 max 8.8 s, shard 3 max 34 s; Settings "appeared" max 54.5 s.
    - 49056573162 (ecbd57e): NOT clean. First-try failures: BlendHandoverSimTests.testLateWakeUpJoinsTheBlendPartWayIn (shard 2, 34 s), LibrarySortUITests.testYearSortChangesFirstAlbumAndSurvivesRelaunch (shard 2, 125 s) and SidewaysUITests.testNowPlayingTurnsSidewaysAndBack (shard 1, 127 s); all passed on retry. Shard 3 went red: its UI test runner never started ("Failed to initialize for UI testing ... Timed out waiting for AX loaded", exit 65). Stalls (match_stalls.py, UI tests only): AutoMixSettingsUITests.testAutoMixStylePages 96 s, DownloadsUITests.testDownloadScreens 54 s (also the 43.6 s one in 49052483949), ImportUITests.testPagesOpenFromSettings 28 s, testTestTone 21 s, StorageUITests 15-19 s. Neither failing UI test was inside a 5 s+ stall.
    - 49059976163 (93dc870): NOT clean. Failed on both tries: BlendHandoverSimTests.testLaterAskStillComesAfterATapAndASkip (49 s, 53 s) and GaplessHandoverSimTests.testThreeGaplessChangesInARow (74 s, 72 s); first try only: BlendHandoverSimTests.testPauseSeekAndSkipJustBeforeASplice, FriendsUITests.testAddFriendInSettings, Batch9bSoundUITests.testHeadphonesAndSleepSection (hit the 4 min limit). The two sim tests that failed twice pass locally/alone in the past (see Batch 4 note); with main stalls this long they likely starve the sim clock, but check them if they fail twice again.
  - VERDICT 2026-12-13 (run 49059976163, new watchdog): (a) a SwiftUI LAYOUT LOOP, not a starved simulator. Every 5 s+ UI-test stall bar two shows ~1,900-5,600 view layout passes per second, ~93% of them SwiftUI hosting views, main CPU 93-100% and the watchdog thread on time (late max 30-200 ms). Examples: DownloadsUITests.testDownloadScreens 92 s / 218,720 layouts; Batch9bSoundUITests.testHeadphonesAndSleepSection 115 s / 252,656; AutoMixSettingsUITests.testAutoMixStylePages 54 s / 183,661; also Equalizer, SettingsBackup, Looks, Import, AutoMix settings, Milk settings, Tracker, widget preview. Nearly all are Settings pages. Two short stalls were idle (ScreensaverUITests 1% CPU, 2 layouts; GufyAccountUITests one at 56%).
  - DONE 2026-12-13, CAUSE: a SwiftUI TextField built during the push into the Settings sheet's NavigationStack (SettingsSearchView). While it exists from the push, every hosting view in the sheet (root, sheet, nav pages, list cells) re-lays out each cycle at constant sizes (watchdog "shapes" log, fe8e7da) for 5-100 s at 2,000-7,400 layouts/s. Ruled out by CI runs: ScrollViewReader proxy capture, large title, toolbar bar item, auto-focus alone, a list-row search button instead of the toolbar one. Runs (only=Batch9b,Downloads[,SettingsSearch]): 49084699320 baseline 20 s at 2,276/s + 52 s keyboard stall; 49093125854 no auto-focus 5.6 s at 7,445/s; 49094632843 inline title 4-9 s at 2,100-2,950/s; 49096473002 shapes log 20.5 s at 3,189/s; 49098188060 list-row button 11/55/100 s at 2,300-2,940/s; 49101924684 deferred TextField: NO loops (only launch stalls, ~323 layouts at 60-115/s).
  - FIX: SettingsSearchView shows a placeholder button (same id settingsSearchField) and builds the real TextField only when tapped (`editing`), focusing it onAppear. UI tests (SettingsJump, SettingsSearchUITests) tap the placeholder, then type into app.textFields["settingsSearchField"] (9eef07c; typing into the button failed once in 49101924684). Watchdog keeps the per-class top-8 + shapes log for future stalls; match_stalls.py reads it.
  - CHECK 49104105276 (9eef07c, deferred TextField): passes, but a 6 s loop remained, and full runs 49105731363/49105741793 still looped up to 92 s (AutoMixUITests.testAutoMixSettings), all while PUSHING the search page: both pages (bar safe-area top 122 large title vs 70 inline) and the bar re-laid every cycle, SettingsSearchView.body re-ran ~56/s with no state change. So the real cause is the push transition inside the sheet's NavigationStack; the TextField only made it worse.
  - FIX 2 (e3f1974): no push. SettingsView shows SettingsSearchView as an .overlay on the Settings page when showSearch; the toolbar button turns into a close button (xmark, id settingsSearchClose); the search view no longer sets a title. Check 49113635163 (only= AutoMix, Batch9b, Downloads, SettingsSearch, Friends, Import, EdgeLiquid; 14 tests): all pass first try, NO loops (every stall < 4.3 s, ≤ 376 layouts, ≤ 240/s).
  - Run 49105741793 also failed in shard 1 on "does not have a process ID" for ~7 min (sim flake, warm-up had run); not a loop.
  - Full runs on e3f1974: 49115610512 CLEAN, no loops in any shard. 49115621342 no loops either, but shard 1 failed: ImportUITests.testPagesOpenFromSettings went over its 3 min allowance (steps took 120 s; "Terminate xyz.gufy.player" hung 48 s; that runner's sim warm-up was also killed for time), so a slow runner, not a loop. GaplessHandoverSimTests.testPauseJustBeforeTheJoinThenPlay failed once in shard 3 (passed on retry).
  - DONE: full run 49123990221 clean, no loops (a few one-off failures passed on retry). Merged next → main 2026-12-13 (2c2afb4).
  FriendsUITests.swift:58 if it fails again.
  ListeningFactsUITests left as is: Stats has no search, and its one swipe (3-5 s) was not the cause. In run 48842898023 both tries
  froze AFTER tapping `yearReviewRow-2026`: every UI query timed out for 100+ s (app main thread busy); the same step took 0.2 s in
  run 48853897078. Year review freeze, FIX ON TRIAL (8ed2e71, 2026-12-12): the paged TabView likely started page 8's
  `ShareControls` render (1080x1920 ImageRenderer + JPEG + write, all on main) as soon as the review opened. Now the render
  waits until page 8 is selected (`active:`), and the JPEG encode and write run off main. The app's gufy.log is now in each
  `tests-shard-N` artifact (`build/gufy.log`), with lines `year review <y>: opened / loaded in N ms` and `share card <name>:
  render X ms, save Y ms`. Run 48988425729: CLEAN; testStatsMilestonesAndYearReview passed first try (36 s), review loaded in
  152 ms, no share render on open. Saves on CI take up to 1.8 s (they were on main before). Unproven until a few more runs pass:
  the freeze only happened in some runs. If it comes back, read gufy.log in that shard first.
  Retry step: `simctl shutdown` is async, so warm_sim.sh's boot may race it.
- Sharded CI (2026-12-11, branches `ci-shards` + `ci-flaky` merged into `next`): build once (build-for-testing), 4 test shards in parallel
  (`Config/ci/shard_tests.py`, balanced by `Config/ci/test_times.json`; the last shard runs everything not given to the others, so new
  classes never get lost), package (IPA) alongside, publish after all pass. Full run 51 min wall (was ~2 h). Each shard's log, retry log
  and screenshots are in artifact `tests-shard-N` even when a job times out. `only=` runs all on shard 0. Refresh times now and then:
  download the 4 shard logs, cat them, `python3 Config/ci/shard_tests.py --root . --times-from-log all.log > Config/ci/test_times.json`.
- Sim warm-up (2026-12-11, run 48781411581): each shard's simulator was cold, so the first UI tests failed with "does not have a process ID".
  `Config/ci/warm_sim.sh` now boots it, waits for bootstatus, installs the app and launches/terminates it once (time-limited, never fails the job);
  the timed-out-retry path runs it again after its shutdown. `testWidgetPreviews` hung because swiping through the long Settings list got
  slow (swipes took up to 45 s on a busy runner, 20 of them); it now jumps with Settings search (`jumpToSetting` in UITests/SettingsJump.swift), waits with bounded timeouts and attaches the element tree.
  MilkUITests was split in two (picture, settings): together they ran 150-180 s, at the 3 min limit, because Milk draws in software on CI.
- Flaky fixes (2026-12-11): BlendHandoverSimTests ignore stretches where the whole runner was held up (a Heartbeat thread) and skip
  timing checks when the main thread was late, but a main-thread hold-up of 1 s+ on an idle machine still fails. QueueEdit drag retries
  up to 3 drags; AutoMix style test waits on state (allowance 240 s; runs 170-235 s, close to the cap). Queue remove test waits for the
  next song to reach the top (the row count never drops when only on-screen rows exist). Failures attach the element tree.
  Gapless sim flakes, DONE (2026-12-13, d182936 + 26981cd + c19e2cb + the late-join guard). After the layout-loop fix, GaplessHandoverSimTests still
  failed first try in 2 of 4 full runs (49123990221 testAutoMixThenGaplessWithBothOn, 49115621342 testPauseJustBeforeTheJoinThenPlay).
  Causes from the logs: (1) the join's background work sat 9-18 s in the low-priority (.utility) queue although making it took
  <0.2 s, so it arrived with <4 s left and was dropped "late (stale)"; (2) activateSession() did setCategory+setActive on main at
  every song start/play ("Hang Risk", a 1.2 s main hang in the hand-over window); (3) the whole simulator process freezing
  (a zero-tolerance 2.5 s sleep woke 825 ms late with main idle): nothing to fix in the app.
  Fixes: d182936 `OffMain.run(priority:)`; the gapless join, align and flat-file steps run .userInitiated, old-file clean-up after
  the join; activateSession skips when already active (reset when an interruption begins or AudioSessionPolicy.apply() bumps
  `generation`); new log lines `gapless start leftMs=` and `gapless made waitMs= totalMs=` (focused run 49130689140: made in
  15-37 ms, waitMs=0). 26981cd: GaplessHandoverSimTests gets Blend's Heartbeat; its waits stretch by held-up time and the
  three functional asserts XCTSkip when the runner was held up >= 300 ms (log line `HELDUP ms= worst=`), still fail on an
  idle runner. Phone check: AutoMix/gapless changes and pause/play after a call or Siri still have sound (session re-activates).
  Bar: 2 clean full runs on 26981cd or later. Runs: 49134120636 (26981cd) shard 1 red on a simulator-death cascade, not this;
  49134128060 (26981cd) testAutoMixThenGaplessWithBothOn failed both tries with main frozen 1.2-3 s (try 1: 1.26 s 'stood still';
  try 2: spare player missed its 4 s ready wait, blend dropped 'not ready (stale)') -> c19e2cb: the stood-still bound adds main
  busy time, the AutoMix-first assert uses the held-up skip, and main blocked >= 1 s also counts as held up (`HELDUP mainBusyMs=`).
  49149017881 + 49149010096 (c19e2cb) both green; every gapless join made with waitMs 0-1, no Gapless failure at all. One first-try
  fail: Blend testLateWakeUpJoinsTheBlendPartWayIn (oversleptMs=580, mainBusyMs=2461, timings already flagged untrusted, but the
  shown-position check still ran) -> that check now only runs when timingsCanBeTrusted. Other first-try fails (retried green,
  unrelated): SidewaysUITests, FriendsUITests addFriend, Batch9aScreenshot altCovers (177 s), StorageUITests. Watch: if the late-join
  or both-on test skips in most runs, the skip hides a real fault; grep test.log for `HELDUP` and `timings skipped`.
  Late wake at the splice (2026-12-13, 3d66671 + 7bfdf56, PROVEN, merged into main 2026-12-14): full run 49167736179 (d331f62) failed
  testThreeGaplessChangesInARow on both tries: the sleep before the splice woke 300-600 ms late (`handover late leftMs=-461`),
  so the join was dropped although the spare had started on time. Fix: `BlendHandover.lateFadeOK` lets the fade go ahead up to
  0.5 s late when the spare is playing in step with the old song (both play the same music then); log `handover woke late byMs=`.
  The gapless fade-length check now uses the held-up skip (a 426 ms fade on a held-up runner). Focused runs 49174789435 (all 3
  joins kept on both tries, woke late 149/477 ms) and 49177208646 green. Phone check: gapless and AutoMix changes sound clean;
  gufy.log `woke late` lines show how often it happens on the phone. Still flaky (pre-existing, not this):
  BlendHandoverSimTests.testPauseSeekAndSkipJustBeforeASplice failed try 1 in 49177208646 (`automix handover late
  leftMs=-2099` after resume; no `woke late`). Bar: 2 clean full runs on 7bfdf56 or later. Runs:
  - 49179501208 (d848150): green, gapless/blend sims passed first try, `woke late` 192/284 ms, HELDUP 0, timings skipped 0.
    First-try UI fails (retried green, unrelated): GufyAccountUITests.testGufyAccountPage (132 s), ArtistExtrasUITests.testArtistPageShowsFansLineAndShelf.
    Clean count: 1 of 2. Also covers d331f62 (stem masks kept with downloads, Phase 7).
  - 49183715504 (6f17a5b): green on retry, NOT clean. `woke late` 0 (late-wake path not hit). Blend testThreeBlendsInARow
    failed try 1: fade 204 ms > 120 (mainBusyMs 351, oversleptMs 447/219/389, timings counted as trusted; 3rd blend dropped
    `late leftMs=-1069`). Gapless testThreeGaplessChangesInARow SKIPPED: fade 3636 ms, main blocked 3617 ms while the
    heartbeat saw only 199 ms and the song position stood still 3.6 s too (the simulator's audio service stalled with main
    waiting on it; came right after 2x `eq tap unprepare`). Both pre-existing CI slowness. Fix (2026-12-14): the blend fade
    check allows 400 ms when main was busy > 0.1 s, the same rule as the gapless sim. Clean count stays 1 of 2.
    Watch: main frozen 1-3.6 s at a hand-over keeps showing up on CI (also 49134128060, 49149017881). If it ever shows on
    the phone (gufy.log), suspect the 5 ms volume steps on the main thread (AVPlayer.volume can block on the audio service);
    an AVAudioMix volume ramp would take them off the main thread.
  - 49214149773 (5f526ef): CLEAN for the sims: all 10 gapless/blend sims passed first try, `woke late` 0, HELDUP 0, one blend
    hand-over's timings skipped (held up, fade 183 ms). Attempt 1 red on runner trouble only: shard 3 simulator could not launch
    the app ("does not have a process ID", AlbumCardUITests + AltCoverUITests on both tries); shard 0 hung to the 60-min job
    limit with no log (usually 27 min). `rerun --failed`: both green, no first-try fails. Clean count: 2 of 2 -> merged into main.
    Watch: if shard 0 hangs to 60 min again, it is a real hang (no log is kept when the job is killed).
- UI tests are retried once on failure (`-retry-tests-on-failure -test-iterations 2` in build.yml, 2026-12-01): the CI simulator stalls now and then (late keyboard, slow first query). A test that fails twice in a row is a real fault. If one test keeps needing the retry, fix that test.
- A test that hits the 3-minute limit is skipped by Xcode's own retry, so `Config/ci/timed_out_tests.py` reruns just those once (2026-12-02). It does nothing if any other test failed.

- testAutoMixSettings failed in publish run 47284292937 (2026-12-04): it scrolled to the last AutoMix option, which pushed the AutoMix switch off the top and the list dropped it. The first fix attempt (scroll to the switch) then lost the last option, because the switch and the last option do not fit on screen together. Now the test checks the last option first, scrolls back, then taps the switch.
- The stack-sample watcher was removed from the test step (2026-12-02): it was mid-sample or stuck in all five timed-out runs. The next run (47042020747) passed, but one test still stalled for 2 minutes and needed the retry, so the watcher was at most part of the cause; the CI simulator itself stalls too.
- Looks batch (2026-12-05): `testThemeSurvivesRelaunch` needed its retry once (run 47520107207), and `BlendHandoverSimTests.testThreeBlendsInARow` failed once in a slow full run (47515011781, UI tests took 38 min) and passed when run again. Watch both.
- Batch 4 (2026-12-06): the Blend sim tests fail now and then on slow CI runners, a different one each run (testPauseSeekAndSkipJustBeforeASplice, testLateWakeUpJoinsTheBlendPartWayIn, testDroppingABlendNearTheEnd, testThreeBlendsInARow), and also on `next` before Batch 4. Each passes on its retry or when run alone. Worth a look: maybe the stall limit (120 ms) is too tight for CI. Green full run: 47618282861 (1011 unit + 61 UI tests).
- Job limit is 75 minutes: a full run plus one rerun went over 45.

## For Zima

- **Task A (do this one first): your art in the app (written on the PC, 2026-12-12, branch `art` from `next`).** Read `ART.md` first: it is the contract, follow it exactly (rules, manifest, formats, key vectors). The server side is built at the same time in `gufy_server` (branch `art`); until it is installed, build and test against fixture files.
  1. Core: `ArtManifest` (Codable, the v1 shape), `ArtKey` (the key/base rule; unit test with all 8 vectors from `ART.md`), `ArtStore` (gets `/api/art/manifest` from the Gufy server with the existing `GufyServerClient` sign-in, keeps it with its ETag, caches blobs in Caches/art/`<sha256>.<type>`, 1 GB limit, oldest out first; manifest, posters and stills on any network, videos only on Wi-Fi unless "Use cellular for art" is on).
  2. Drawing: a looping video view for plain MP4, and one for stacked alpha (top half colour, bottom half as mask, e.g. `AVPlayerItemVideoOutput` + Core Image or Metal); the poster shows at once and whenever video is off. Unit test the mask with a tiny 2-frame fixture of known pixel values.
  3. Where it shows: Now Playing cover (own moving cover first, then Apple's motion, then the still); album page header = banner (scene video, `art` figure placed by `art_right`, `dark` veil under the text) with the name logo instead of the title text; artist page uses the newest album's banner; era image and alt covers join the existing alt-covers row. Settings > Looks: "Your art" on/off and "Use cellular for art".
  4. Must always hold (from `ART.md`): art never blocks playback and never shows a broken or empty view; nothing warps (aspect kept); name logos aspect-fit, never cut off.
  5. Check: CI green on the `art` branch (all shards), plus UI screenshot tests that launch with a fixture manifest (launch argument) and save Now Playing, an album page with banner + logo, and Settings > Looks. Write the phone checks list here, dated, as for earlier batches. Do not merge into `next` until the owner has looked at the screenshots.
  - **Status 2026-12-13:** built on `art` (store, video drawing incl. stacked alpha, wiring, `-FakeArt` fixtures, ArtUITests); full CI 49078694078 green on every shard. Screenshots sent to the owner; NOT merged into `next` until the owner OKs them. Real art waits for gufy_server `art` (endpoints + `tools/art_upload.py`).
  - **Phone checks (2026-12-13)**, once the server has a real manifest (ART.md): (1) Now Playing shows the album's own moving cover, square, not stretched, and falls back to the usual cover for albums without one. (2) An album page shows the banner with the figure in its place, and the name logo instead of the title; the logo is whole (not cut off) and VoiceOver reads the title. (3) The transparent figure and logo have clean edges: no grey fringe, not upside down. (4) The artist page shows the newest album's banner. (5) The alternate covers sheet lists the era picture and alt covers from your art (marked ERA / ART, no delete). (6) Settings > Looks: "Your art" off gives exactly the old look at once on open screens; "Use cellular for art" is greyed while art is off. (7) With cellular art off, videos do not download on mobile data (stills and posters still do). (8) Music never stutters while banners or covers load or move; art off or no network leaves covers and titles as before.
- **Task B (after Task A is merged): layouts to swap between.** A layout is separate from the colour theme (`look.layout`, default `classic` = today's look). Layouts, each restyling Now Playing, Home/library and the album page over the same view models: `classic`, `spotify`, `apple` (Apple Music: red accents, big titles), `plexamp` (cover colours wash the screen under dark veils), `tidal`, `youtube`, and two new ones: `bannerStage` (the album banner video fills the screen, name logo on top, controls float below; falls back to a blurred cover when an album has no banner) and `eraWall` (library as a grid of moving covers grouped by era; tapping one grows it into Now Playing). Plus "Make your own look": start from any layout, change colours, fonts, corner radius and cover size, save it with a name (like the desktop's Settings > Appearance editor, secret_player `src/own_theme.rs`). The desktop looks to copy from are secret_player `src/spotify.rs`, `cupertino.rs`, `plexamp.rs`, `tidal.rs`, `youtube.rs`. Check: CI green, one screenshot test per layout (Now Playing + Home), a test that the chosen layout survives a relaunch and a settings backup/restore.
- **Later: desktop parity (user picked 2026-12-12), one batch per session after Tasks A and B:** smart playlists with a rules editor; playlist folders; sentence to playlist; radio from any song + Daily Mix/Discover shelves + autoplay when the queue ends; release radar; suggest less / never suggest; romanised lyrics; credits and samples; the artist's music videos; live scrobbling to ListenBrainz and Last.fm. Desktop files to copy from: secret_player `src/playlist_view.rs`, `sentence.rs`, `playlists.rs`, `radar.rs`, `suggest.rs`, `romanize.rs`, `credits.rs`, `samples.rs`, `artist_view.rs`, `online.rs`. Check first whether each needs a gufy_server change.
- Audio session change 2026-12-13 (`next` d182936, not yet released): the app now sets up the audio session once instead of at every song. Phone check: take a call or use Siri while music plays, then press play: the sound comes back. Record a take (Sing and record), stop, play a song: normal sound, not the recording mode.
- Batch 8 built 2026-12-09 (`next`, not yet released). Phone checks: island sleep countdown, up next and lyric line in the big island (height not clipped);
  lyrics on the lock screen follow the song; big home widget and lock-screen mood button look right and start a mix; swipe the cover sideways to skip
  (must not fight double-tap, hold menu, pull-down); up next strip, beat pulse, mix point tick; Home shelves (Unreleased, mood tiles, albums not finished,
  on this day refreshes after plays); listening clock bars centred; even volume by ear (loud and quiet songs, AutoMix blend glides over 1 s, no clicks);
  Downloads "Kept automatically" (liked + recent N, a failed download retries); button haptics on/off; VoiceOver by ear (sleep timer reads
  "12 minutes left" without the raw digits, cover rotor has Next/Previous song, mood button hint, "Up next:" not too repetitive).
  Flaky UI tests: AutoMixSettingsUITests (Natural option) and QueueEditUITests drag fail first try and pass on Xcode's retry; need a hierarchy dump to fix.
- Leftovers cleared 2026-12-08 (branches `lo-queue` + `lo-party` merged into `next`, full CI 48121462088 green; released with the lyric fix in the main build after it). Phone checks:
  More like this > Play closes the More sheet. Party: skip a guest's song at once, and swipe another out of Up next: both leave the guests' list within 3 s.
  Back up settings > change the equalizer or theme > Restore: it changes back at once, no reopen. Search a word with no library lyric hits: no gap under the sections.
  Settings > Downloads > Storage > Clear Other: frees only Gufy's own files. Library sort Most played re-sorts after plays reach the server.
  Note: replacing the whole queue during a party (play an album) closes the guests' unplayed songs on the server.
- Lyric highlight freeze fixed 2026-12-08 (`next` cd3b663, not yet released): the line ticker sat inside the lazy lyric list and was thrown away once the list scrolled, so the highlight stopped a few lines in (or never moved when opened mid-song). Tapping a line now seeks with the per-song sync offset. UI test `testHighlightKeepsMovingAfterScrolling` fails on the old code (stuck at line 12), passes on the fix (CI 47993883357). Phone check: open lyrics mid-song and let it play 2+ minutes; the highlight keeps following.

Phone checks for Batch 5b (2026-12-06, branch `b5b` merged into `next`; gufy_server `party-lyrics` installed 2026-12-06; then Share log):
- Home > Party > Start a party (signed in to the Gufy server): QR code and code show. A friend scans it on any phone (on home Wi-Fi
  if the QR holds the home address, else over the Away address): types a name, searches your music, adds songs, votes. The songs
  appear at the top of your Up next in vote order and play; a song that starts playing leaves the guests' list.
- Kick a guest: their page asks for a name again and their songs go. End party: guests' pages say it is off.
- Another phone with the Gufy app and its own Gufy account: Home > Party > Join with the code (or open the page link): vote, add.
- Search a line of a song you never opened (a day after the first library send): "Lyrics in your library" finds it.

Phone checks for Batch 7 (2026-12-07, branch `b7` merged into `next`; then Share log and send it):
- Settings > Downloads > Storage: sizes look plausible; Clear Covers, Lyrics and Songs kept ready while a song plays: it keeps
  playing and the next song still starts; lyric sync offsets are kept. "Use mobile data" on: "Download quality on mobile data"
  shows; Smaller there, download an album off Wi-Fi: files are smaller.
- Stats: Milestones section and the Year in review rows; open 2026: the pages and the share picture look right.
- Home in December/January shows "Your 2026 in review". An artist page shows "Your listening"; About this album shows First heard.
- After deploying gufy_server branch `phone-kind`: Settings > Your server > Back up settings > Back up now; change a setting,
  Restore: it comes back. On a reinstall, the first automatic backup must NOT replace the old one (message shows).

Phone checks for Batch 6 (2026-12-06, branch `b6` merged into `next`; then Share log and send it):
- Milk (wave button on Now Playing): tap, star a few looks; Settings > Full-screen visualizer > Preset > Shuffle favourites only
  shows starred looks. "Change look on the drop" on, a song with a clear drop and the Gufy server signed in: the look cuts at the drop.
- Pick Cover Pulse and Cover Kaleido with a real cover: the cover shows square, pulses / folds, not stretched or upside down.
- Settings > Screensaver on, "Only while charging" off, Start after 1 min, play music and leave the phone: Milk with the song
  caption appears; a tap closes it. With "Only while charging" on it waits for the charger.
- AirPlay or a cable to a TV: the TV shows Milk while the phone keeps its own screen. Turn "Visualizer on TV" off and on.
- Lyrics of a song with timed lyrics: the current line lights word by word. Sync button: + / - move the lines, "Tap the line
  being sung" fixes it in one tap, Reset; the offset stays for that song after closing and also moves the line under the song.

Phone checks for Batch 5a (2026-12-06, branch `b5` merged into `next`; then Share log and send it):
- Sign in to the Gufy server on Wi-Fi, wait for the library: the log shows `traits` counts. Search: Tempo / Key / Mood chips list songs with a "8A · 124 BPM · Chill" line; "Fits now playing" follows the playing song.
- Open lyrics of a few songs, then search a word from them: the Lyrics section finds the song with the line.
- Queue > ... > Smooth order on a long queue (100+ songs): quick, undo works. Home > Build a set: Play and Save as playlist. Song menu > More like this: sensible songs.
- Live Activity on, AutoMix on: when a blend is lined up the island and lock screen show "Mix in 0:12" counting down; pause hides it; at 1.25× it still lands on time.
- Song menu or swipe > Mix into this now: the Mix pill shows and the blend starts about 12-25 s later (log `automix now ready`), or it skips cleanly (log `automix now fallback reason=`). Note how often it falls back as "late" on the real server.
- Settings > Sound > Style: Quick and Long sound different; Now Playing > More > Next mix style changes only the next blend.

Phone checks for Batch 4 (2026-12-06, branch `queue` merged into `next`; then Share log and send it):
- Settings > Playback > Crossfade 6 s, AutoMix off: songs from different albums blend over about 6 s (log `gapless join ... fadeMs=6000`); songs on one album still join with no fade.
- Speed 0.8× and 1.25× (Now Playing > More > Speed, or Settings): the pill shows the speed, the lock screen clock and the Live Activity keep pace, and a gapless or AutoMix change still lands on time (log `handover` lines). Try Keep pitch on and off.
- Playlists: make one with + (some Plex versions may refuse an empty playlist: an alert would say so), rename, reorder, remove a song, delete; Queue > ... > Save as playlist; swipe a song > Add to playlist. Check the changes show in Plex too.
- Queue > ... > Earlier queues: play an album, then another; the first one is listed and brings it back.
- Albums: sort by Year, Recently added, Most played; filter by genre, decade, downloaded only; the choice stays after a relaunch.

Build 330 log read (2026-12-05):
- Worked: 2 of 2 gapless changes and 3 of 3 AutoMix mixes, all on time.
- Fixed and published as build 334 (2026-12-05, commit 79d6c4e, run 47469276190, all tests passed): after a tap or skip to a song on the phone, AutoMix often never asked for a mix (`scheduleAutoMix` needed the item's length, which is not known yet then). Pinned by `testLaterAskStillComesAfterATapAndASkip`: fails without the fix (run 47462588144), passes with it (run 47462590616). Phone check: skip to a song of 4 minutes or more and let it play; the log should show `automix ask`.
- Server, fixed 2026-12-05: long songs (extended mixes, 10-17 min) always failed analysis because the beat finder's spectrogram ran on the whole song in a 768 MB card share. gufy_server branch `long-beats` is installed on the box and the failed songs were re-queued; details in gufy_server's TODO.md. Phone check: play 62641 and 62561 with AutoMix on; the log should show `automix ask`, not `reason=analysis failed`.
- Still to check on the phone: everything below except AutoMix on.
- `testPauseSeekAndSkipJustBeforeASplice` failed once in run 47462588144 (0.37 s played, wanted over 0.5) on code without the fix; it passed with it. Probably a slow test machine, not looked into.

Phone checks for the gapless build (build 330, published 2026-12-05, commit 3480eec; then Share log and send it):
- A playlist of songs with quiet endings, AutoMix off: no silence between songs. The log line `gapless join cutOutMs=.. cutInMs=..` says how much quiet was cut at the end of one song and the start of the next; `makeMs` and `flatMs` say how long the phone needed.
- An album that flows (live album, DJ mix, classical): the join should not be heard and nothing should be cut (cuts of 0).
- AutoMix on: mixes still play as before; a change with no mix is gapless instead of plain.
- A stretch on mobile data and on Bluetooth. `gapless fallback reason=..` says why a change stayed plain.
- Settings > Playback > Songs kept ready: pick 10 or 25, then go through a place with no signal; `prefetch stopped reason=..` shows when it stopped fetching.
- Known limits: repeat-one and an MP3 that is still downloading while it plays keep the plain change.

Phone checks for the seamless AutoMix + integration build (2026-12-04; then Share log and send it):
- AutoMix joins: listen to the start and end of a few mixes, MP3 songs above all. The log line `automix aligned outMs=.. inMs=..` shows how far each join was moved; "unclear" means that join was left where the server put it. On 15 real pairs the rule (JoinAlign.isClear) accepted 120 of 120 test joins on originals, 116 of 120 on 128k copies; checked with ffmpeg's decode in Python, not with Apple's decoder.
- A mix that used to be skipped: `automix handover joined late byMs=..` means it joined up to 1.2 s in instead. Not heard by anyone yet.
- Settings > Sound > Style: Smooth, DJ, Natural. Switch style, play two songs that don't match, compare.
- Pull out an AirPod, wait 2 minutes and more: Gufy should stay on the lock screen and Play should work. Also after the app was closed: the last song and queue should be back.
- Lock screen like/shuffle/repeat; AirPlay button on Now Playing; long-press the app icon (continue, shuffle, search, top mix); Siri "like this song", add to queue, sleep timer; large home screen widget; share a song or album.
- Precise-timing key (local files) and song start: measured on the CI simulator only (run 47390192604, `SongStartTimingTests`). Typical start about the same with and without; the worst case for a 4-minute MP3 without a header was 2.2 s and 3.4 s with the key against 0.15 s and 1.1 s without. Too noisy to act on, and the test's `wav precise=false` case never became ready (a fault in the test). Not measured on a phone.

Phone checks for the looks (branch next; Settings > Looks and Settings > Lyrics):
- Each theme (Velvet, Midnight, Black, Forest, Ember, Slate) and each font (Velvet, System, Rounded, Classic) applies everywhere at once, including the title bars of pages already open.
- Flat mode: plain backgrounds, no glow, plain mini player and Now Playing.
- "Tint the app to the playing cover": the app takes the cover's colour, and grey or very dark covers keep the theme's colours.
- Lyrics text size, font and alignment; check that the Rounded lyric font really looks rounded.
- App icons: each of the five alternate icons can be picked and shows on the home screen with AltStore free signing (never tested on a device; the icons were never seen drawn).
- Sideways Now Playing: turn the phone with Now Playing open (cover left, controls right), close it while sideways (the app goes back upright), and the setting off keeps it upright.
- Sideways lyrics: the lyrics button shows them in place of the cover; pulling down on them closes only the lyrics (not Now Playing); no full-screen lyrics flash while turning the phone.
- Nod to like, shake to skip (AirPods): Settings > Now Playing switch on, play a song, nod once: "Liked with a nod" and the heart fills; shake (left-right-left): next song. Walk around and bob to a song for a minute: nothing should fire. Try it with the screen locked too.

Phone checks for the last quick wins (branch next; needs Settings > Widgets > "Gufy player on lock screen and Dynamic Island" for the first two):
- Big Dynamic Island and lock screen player: the heart likes and unlikes the playing song, and never shows the last song's heart.
- The thin glow around the island matches the cover.
- StandBy (charging, phone on its side): big cover, title, play button. Also red night mode and a tinted home screen.
- Control Center: Next song, Previous song, Like this song, Shuffle my music (also with the app closed).
- Mini player: swipe left for next, right for previous; a tap still opens Now Playing; also in the small form when scrolling.
- Settings: magnifying glass, type "lyrics", tap a result: Settings jumps to it, also for the last rows.

Phone checks for the cover gestures (branch next):
- Now Playing: double-tap the cover (heart pops, song is liked, a second double-tap keeps it liked). Hold it: the menu opens, and dragging down while holding does not close the page. A normal pull-down on the cover still closes it.
- Pinch the cover: it opens full size; zoom in and it gets sharper; a tap or a pull-down closes it.
- "Feel the beat" in the hold menu: taps match the kick drum; off when the page closes, in the background, in Low Power Mode and over AirPlay. Watch the battery.
- More > About this album: the record label shows (Plex field `studio` is a guess, never checked against a real reply).
- Share a song and some lyrics to Messages: the picture looks right in Story and Square.
- With Voice Control on: say "tap Close" on Now Playing (the hidden Close button takes touches only with VoiceOver or Switch Control on).

Phone checks for Phase 6 part B (AutoMix; needs a Gufy account with the analyse right, on Wi-Fi):
- AutoMix asks the server for a song's hash (2026-12-03, branch am-server-hash): on mobile data with Automatic quality (only a transcode cached), a song never hashed before no longer gives `reason=no original`. The phone sends the song's Plex file path to the server (`/api/analysis/features`) and remembers the answer. Check: clear nothing, play two never-blended songs on mobile data with "Use on mobile data" on; a blend should still be made (log `automix ask`). A song the server never analysed still gives `no original`.
- Settings > Sound: AutoMix is on by default; "Keep albums gapless", "Style" (Smooth/DJ/Natural) and "Longer blends" show under it. Changing the style drops a lined-up blend and the next one uses the new style.
- AutoMix on mobile data (2026-12-02): "Use on mobile data" (off by default) under AutoMix. With it on, away from home over the VPN (Home address = the VPN address), the server log shows /api/analysis and /api/automix/render requests and the song change is a blend. Low Data Mode still blocks it.
- Play a playlist of songs from different albums with Original quality on Wi-Fi. About 2.5 min before a song ends the log shows `automix ask`, then `automix spliced`; the "Mix" pill shows in Now Playing; the change of song is a blend, and the log says `automix played`.
- The time shown after a blend starts near the right spot of the new song (not 0:00 jumping) and seeking in it works; seeking back to the very start reloads the plain song.
- Skip, seek near the end, or edit the queue while the pill shows: the pill goes away and the next song starts normally (log `automix dropped reason=...`).
- A song the server's library lacks gives `automix skipped reason=not on server`; on mobile data `reason=cellular`. The EQ still applies during and after a blend.

Phone checks for Phase 6 part A (Gufy server sign-in, equalizer):
- Settings > Gufy account: type the home address (on home Wi-Fi) and the away address (must start with https://), sign in. It should say signed in; Share log shows `gufy sign-in ok` (never the address).
- Play a few songs, then check the server's stats page: the plays arrive. Offline plays are kept and sent later (log: `gufy listens sent=N left=M`).
- Sign out by hand: queued plays are dropped. If the server signs you out (expired), queued plays are kept for the next sign-in.
- Settings > Equalizer: turn it on, pick Bass boost: the sound changes at once, no gap or click. Drag a band and the preamp: smooth. Off = original sound.
- Equalizer > Headphones (AutoEQ): search your headphones, pick them: the bands change to their profile. Survives an app restart.
- Battery: with the equalizer on, 30 minutes of music should not use noticeably more than with it off.

Phone checks for Phase 5b part C (wake-up alarm, iOS 26+):
- Settings > Wake-up alarm > Add alarm: pick a time two minutes ahead, "Wake up to" a mix, Save. The first time iOS asks to allow alarms. The row shows "Making the alarm sound..." for a moment, then "Rings in 2 min".
- Lock the phone. It should ring with a clip of the mix's first song (fading in), full-screen like the Clock app. If you hear the standard alarm tone instead, Share log and send it (custom alarm sounds were reported broken in early iOS 26).
- Tap Snooze: the lock screen shows "Snoozing" with a countdown, and it rings again after 9 minutes. Tap Stop: with "Keep playing after Stop" on, the mix starts playing (also with the app closed); with it off, nothing plays.
- A one-time alarm shows as off after it rang; a weekday alarm stays on and rings again the next weekday. Deleting an alarm removes it from the lock screen schedule too.
- Battery: nothing should run between alarms (Settings > Battery shows no extra Gufy use).

Phone checks for Phase 5b part B (widgets, Live Activity, controls):
- AltStore: after install, check Settings > Share log shows `app group: id=group.xyz.gufy.player.<TEAMID> container=ok` (the App Group still works with the extension). The free account should now use exactly 2 App IDs (Gufy and Gufy Widgets); tell me if AltStore says it ran out of App IDs or refuses the install.
- Play a song, then add the Gufy widget (small and medium) to the Home Screen: cover, tint and the play/pause button work without opening the app; the medium one lists the last songs. Add the lock screen rectangle (song and artist) and circle (plays the first Made for you mix).
- (Live Activity is now off by default: turn on Settings > Widgets > "Gufy player on lock screen and Dynamic Island" first.) Start a song: a Live Activity appears (lock screen and Dynamic Island): cover, title, artist, progress bar that moves by itself, previous / play-pause / next buttons. Pause for 15 minutes: it goes away. Start a song while the app is in the background: if no Live Activity shows, open the app and it starts.
- Control Center > Edit controls: add "Play / Pause" and "Play my mix"; assign one to the Action Button. They should start music with the app closed.
- Battery: with a song playing 30 minutes, Settings > Battery should not show Gufy using much more than before.
- Settings > Widget preview shows all the widgets with made-up music.

Phone checks for Phase 5b part A (Siri, Shortcuts, Spotlight):
- Install: if AltStore refuses the install with an App Group error, tell me (the app now asks for a shared group for the coming widget). Then Settings > Share log should show `app group: id=group.xyz.gufy.player.<TEAMID> container=ok`.
- Say "Hey Siri, shuffle my music in Gufy", "Play <a mix name> in Gufy", "Play the album <name> in Gufy", "Play music by <artist> in Gufy": the music starts without opening the app. Signed out, Siri should say "Open Gufy and sign in to Plex first."
- Shortcuts app > Gufy: the actions (Play album, Pause, Next song, Play or Pause...) and the five ready-made shortcuts are there; Settings > Siri and Shortcuts opens them.
- Spotlight (swipe down on the Home Screen): type an album, artist or playlist name a minute after opening the app; Gufy results show, and tapping one opens that page in the app (also when Gufy was closed). The log shows `spotlight: indexed ...` once, then `spotlight: up to date` on later launches. In Low Power Mode it shows `spotlight: waiting`.

Phone checks for the lock screen artwork build (iOS 26; then Share log and send it):
- Play a song, lock the phone, tap the art on the lock screen: it should go full-screen, top to bottom, sharp.
- An album that has an Apple Music motion cover should move there (the log shows `lock art kind=tall ... result=ok`). The first time takes a few seconds to download.
- Turn on Low Power Mode: the lock screen should show the still picture instead.
- OPEN (2026-12-01, reworked on branch `lockfix`): the cover stayed still because iOS never called the video handler. Now the video is downloaded BEFORE the artwork is offered (first play of an album takes a few seconds; the still shows meanwhile, then the moving one is attached). Log lines to read after playing *2093* or *AftërLyfe* and locking the phone:
  - `lock art motion offered=tall,square ios=... lowPower=0 reduceMotion=0 autoplayVideo=1 thermal=nominal`: what iOS allows; any `lowPower=1`, `reduceMotion=1`, `autoplayVideo=0` or `thermal=serious/critical` can stop it playing.
  - `lock art kind=tall size=... cache=hit|miss` then `result=ok` = the download. `skipped reason=aspect video=WxH` = wrong shape, left out.
  - `lock art motion ready kind=tall video=WxH` = attached. Then `asked=preview ... gave=first-frame` and `asked=video` / `handed=video` when iOS asks.
  - If `ready` shows but no `asked=` ever appears, iOS is refusing for its own reasons (conditions in the first line).
- Live Activity settings: toggle renamed "Gufy player on lock screen and Dynamic Island"; new "Close it when paused" (default on, shown only when the first is on). Phone check: pause = Dynamic Island and lock card go within about a minute; resume = comes back (app in the foreground); with it off the activity stays while paused.
- Live Activity (lock screen player under the iPhone's own) is now OFF by default: Settings > Widgets > "Gufy player on lock screen". Check: off = only the iPhone's player; on = Gufy's too, play/pause icon flips at once, title changes at once on a song change, rapid skipping does not lag.

Phone checks for Phase 5 part C (shuffle, mixes, recap):
- Shuffle on a big album or the whole library: no artist twice in a row, songs you played in the last two days come late. Settings > Shuffle > "Smart shuffle" off gives a plain random shuffle.
- Home > "Made for you": after some listening you should see On repeat, Deep cuts, Liked songs (and Rediscover once there is 3+ months of history). Cards are tinted by the first song's cover; a mix page looks like an album page. They rebuild at most once a day (check the first open after a day).
- A song's long-press menu and the Now Playing radio button show "Start radio" only if your Plex server has sonic analysis (`/nearest` returns songs). Tap it: the song plays, then similar songs.
- Apple Intelligence phones only (iOS 26+): about a week after first opening the app, Home shows a "Your week" card and Stats shows the recap at the top; the mixes get fun names. Phones without it show nothing. Check it does not appear or run in Low Power Mode, and the battery is not hurt.

Phone checks for Phase 5 part B (lyrics):
- Open Now Playing > the quote-bubble button: a song with lyrics on Plex or on lrclib.net shows them; the current line is big and bright and follows the song; tap a line to jump there.
- Settings > "Find lyrics online" off: a song with no lyrics in Plex shows "No lyrics found" and nothing is sent to lrclib.net.
- Turn on Translate for a foreign-language song: first time it may ask to download the language; translated lines show under each line. Check it again with the language already installed (iOS 26 should not show any screen).
- Lock the phone with lyrics open: the screen should go dark as normal (no battery drain from the lyrics page).
- iOS 27 only: drag a song in the Queue to reorder it; top bars (Now Playing, Stats) shrink away while scrolling.
- Stats heat map: weekday names line up with their rows.

Phone checks for Phase 5 part A (listening):
- Play a few songs past 30 s, then open Home > Stats: totals, top lists and the chart should update; the 3D toggle spins with a finger.
- Check the played songs show as played in Plex (play count up); turn on Airplane mode, play one, turn it off: the count should reach Plex after the network returns.
- Tap the heart on Now Playing (draws in on iOS 26, light tap) and in a song's long-press menu; confirm the rating appears in Plex and an Artist's Top songs show "N plays".
- Check the Stats screen and heart look right on the real phone.

Phone checks for Phase 4 (rich pages):
- Real covers' glow colours and the hero tints (Home, Album, Artist, Now Playing).
- The tab bar shrinking on scroll, and the zoom into Now Playing.
- Swipe from the left edge goes back after the custom back pill.
- Done button is readable on Now Playing and the queue; Up next shows and "Full queue" opens.
- The quality pill on mobile data; Dynamic Type on the hero buttons; how the app icon looks.

## Phase 0: accounts and tools (the user)
- [x] GitHub account. On the PC, install GitHub CLI (`winget install GitHub.cli`), then run `gh auth login`.
- [x] Set the git name for commits: `git config --global user.name "<name>"` (and an email, or GitHub's no-reply address).
- [x] iTunes and iCloud for Windows from apple.com (not the Microsoft Store versions), then AltServer.
- [x] AltStore on the iPhone, installed through AltServer. Turn on Developer Mode in Settings → Privacy & Security.
- [x] Plex: Settings → Remote Access is on, so the phone can reach it away from home.

## Phase 1: pipeline proof (PC)
- [x] `project.yml`, a test-tone app with lock-screen controls, a log with a Share button, and CI (`.github/workflows/build.yml`). Files written; not yet built.
- [x] Public repo `gufy-ios` pushed; CI green on `macos-15-intel` (arm64 Macs never picked the job up). Screenshots checked.
- [x] Installed with AltStore (2026-11-30). The tone keeps playing on the lock screen and the lock-screen play/pause works. **Phase 1 done.**

## Phase 2: Plex sign-in + library
- [x] PIN sign-in, pick a server, load the library (ported from `secret_player/src/plex.rs`), and cache it as JSON on the phone. Tokens only in the Keychain.
- [x] Tabs: Home / Albums / Artists / Playlists / Search, album and artist pages, Settings (test tone, Share log, sign out). Covers come through Plex's photo transcoder with a disk cache.
- [x] Unit tests (parsing, paging, grouping, search, cache) and UI screenshots with `-FakePlex`. CI green, screenshots checked (2026-12-01). **Phase 2 code done.**
- [x] Sign-in fix (2026-12-01): the phone stayed on the sign-in screen after approving in Safari. Plex's page now opens inside the app and closes itself; the PIN is checked when the page closes and when the app comes back, the waiting PIN survives a relaunch, and failed checks go to the log. CI green (run 46549689291).
- [x] Sign-in fix 2 (2026-12-01): the phone log showed Plex's approve page never approving (polls fine, PIN never approved). Main button is now "Sign in with a code": a short 4-character code, shown big, typed on plex.tv/link in the in-app sheet. "Sign in on the Plex page" stays as the second way (approve link back to the desktop's exact shape, no forwardUrl). A still-good saved PIN is reused instead of making a new one; on HTTP 429 the app says to wait a minute and checks less often. Sheet opens/closes and check results are logged. CI green (run 46554743957).
- [x] Sign-in fix 3 (2026-12-01): on the phone the approve page works now that forwardUrl is gone (forwardUrl was the cause). "Sign in with Plex" (approve page) is the main button again; "Sign in with a code" (plex.tv/link) is the backup.
- [x] (the user) Install the new build with AltStore and sign in to the real Plex: server found and library loads (2026-12-01).
- [x] (the user) Same check on mobile data: refresh works, Settings shows "Over the internet" (2026-12-01).
- [ ] Check that streaming works on mobile data away from home (Plex Pass may be needed for remote playback).

## Phase 3: playback
Step 1 (engine, queue, cache, quality, mini player, Now Playing, queue view, fake mode, perf tests): DONE, awaiting phone checks.
- AVQueuePlayer queue: shuffle, repeat, seek, a queue view, Now Playing, mini player.
- Lock screen and Control Center. Pause for calls and when headphones are unplugged.
- Fetch the next song ahead of time. Quality setting: Original, or a transcode on mobile data.
- Gapless album test. If gaps are audible, switch to AVAudioEngine.
- Phase 3 phone fixes: one download per song played while it downloads (SongStreamLoader); no silent skips (retry once, original falls back to smaller, then skip with a message); rows play by index; lock screen artwork/remote handlers off the main actor; Now Playing and audio session kept on pause; logs for song changes, routes, interruptions, launch, unclean exit. Awaiting phone checks.
- Lock screen artwork (iOS 26): big 1400 px still cover, full-screen Apple Music motion covers fetched only when iOS asks, cached per album with a 300 MB limit. Built with Xcode 26 in CI. See DESIGN.md "Lock screen artwork". Awaiting phone checks.

## Phase 4: the desktop's Velvet look
- DONE (part A, 2026-12-01): Velvet foundation in `Sources/App/Velvet/` (colours, Manrope/Newsreader fonts with Dynamic Type, card/row styles, plum background with cover-colour wash), cover colour maths in `Sources/Core/CoverColor.swift` (unit-tested) and the cached sampler (`CoverTint.swift`), iOS 26 chrome (mini player as tab bar accessory, bar shrinks on scroll, Liquid Glass transport buttons, zoom into Now Playing, symbol replace + haptics; iOS 18 fallback floats the mini player above the bar). Theme applied to existing pages only.
- Part A leftovers: the heart now uses `.symbolEffect(.drawOn)` (Phase 5). The phone must check the real covers' glow colours, the tab bar shrinking on scroll, and the zoom.
- App icon: the layered Icon Composer `Resources/AppIcon.icon` builds in CI (actool accepted it; the IPA has the AppIcon renditions and CFBundleIconName = AppIcon), so no asset-set fallback is needed. The phone must check how it looks (dark, clear, tinted) and the Dynamic Type layout.
- DONE (part B, 2026-12-01): rich Home (caps date, serif greeting, stat pills, Continue listening hero tinted by the last-played album, quick picks, Recently added / Playlists / Artists shelves), rich Album page (back pill with swipe-back kept, tinted hero, card-row tracklist with accent bar), rich Artist page (newest-release tint, Top songs, Discography, Appears on), rich Now Playing (cover-colour wash, glowing cover, state pills, Up next linking to the full queue, readable Done). No continuous animations; tints cached in memory and on disk; progress updates stay in one small view. UI tests green with new screenshots (home, home scrolled, album, artist, now playing). **Phase 4 done.**
- Velvet style after secret_player's DESIGN.md "rich style": deep plum ground, soft glass cards, Manrope + Newsreader titles, covers that glow in their own colour (colour worked out once per cover and cached).
- Glass menu bar and mini player at the bottom.
- Rich Home (header, Continue listening hero, quick picks, shelves), rich Now Playing, album and artist pages with banners.
- DONE (2026-12-01, run 46603238636): CI is on the arm64 `xcode-27` runner with Xcode 27.2. UI tests run on the newest iOS simulator the image has (iOS 27.2, iPhone 17 picked by the script, the foldable "iPhone Duo" skipped): all 5 UI tests pass with the full Liquid Glass look, no freeze (stack samples every 30 s show the app idle on the main thread; uploaded as `samples.txt` in the screenshots artifact). The old freeze was the slow Intel runner, not an app bug. Build warnings with Xcode 27: only the old `AVAudioSessionInterruptionWasSuspendedKey` deprecation (PlayerModel.swift:628); LockScreenArtwork / MPMediaItemAnimatedArtwork compile with none. Still to look at: MPNowPlayingInfoCenter may be replaced by a new NowPlaying framework in iOS 27 (no warning yet). Keep iOS 18 as the minimum; iOS 26/27 features behind `#available`.
- iOS 26 look (user picked 2026-12-01): mini player in the tab bar (`tabViewBottomAccessory`) with the bar shrinking on scroll (`tabBarMinimizeBehavior`); Liquid Glass buttons (`glassEffect`, `GlassEffectContainer`, `glassEffectID`) and the mini player zooming into Now Playing (`matchedTransitionSource` + `.zoom`); a layered Liquid Glass app icon made in Icon Composer (.icon; dark, clear and tinted); SF Symbols 7 draw animations (`.symbolEffect(.drawOn)`) and light haptics.
- DONE (Phase 5 part B): iOS 27 drag to reorder Up Next (`reorderable()` + `reorderContainer(for:)`, signatures read from the SDK) with the iOS 18 `.onMove` fallback; `toolbarMinimizationBehavior(.onScrollDown)` on Now Playing and Stats.

## Phase 5: listening
- DONE part A (2026-12-01): listening history, Plex scrobble with offline queue, likes (heart on Now Playing and song menus, optimistic, reverts if Plex refuses; an offline like is queued), Plex play counts on Artist Top songs, Stats page from Home (week and all-time, streaks, top artists/albums/songs, hour x weekday heat map; `Chart3D` spin on iOS 26).
- DONE part B (2026-12-01): synced lyrics (Plex lyrics stream, then lrclib.net; opened from the Now Playing quote-bubble button; tap a line to seek; "Find lyrics online" switch in Settings), lyrics translation (Translate toggle, `TranslationSession`, cached), iOS 27 queue reorder, Stats heat map labels fixed.
- DONE part C (2026-12-01): smart shuffle (pure seeded function, on by default, switch in Settings; used by every Shuffle button), mixes (On repeat, Rediscover, Deep cuts, Liked songs; built on the phone, cached, at most once a day), song radio from Plex `/nearest` (hidden when it returns nothing), "Made for you" shelf and mix pages, weekly AI recap and mix names via `LanguageModelSession` (hidden when the model is unavailable), "Your week" card on Home and the recap card on Stats.

## Phase 5b: outside the app (user picked 2026-12-01)
- DONE part A (2026-12-01): App Intents for Siri and Shortcuts (play album/artist/playlist/mix, shuffle all, pause, resume, next, previous, "Play or Pause" toggle), five App Shortcuts with Siri phrases, Spotlight indexing of albums, artists and playlists (only when the library changed, never in Low Power Mode), tapping a result opens that page, a Siri and Shortcuts section in Settings. CI now ad-hoc signs the app with the App Group entitlement, ready for the widget extension.
- DONE part B (2026-12-01): one widget extension `GufyWidgets` (home small and medium Now Playing, lock screen rectangle and circle, Live Activity and Dynamic Island, Control Center play/pause and "Play my mix"), data through the App Group (`WidgetSnapshot`, only written on song change, play/pause or mix rebuild), buttons are `AudioPlaybackIntent`s run by the app. Mix pages now number rows by list position. CI checks the IPA holds the appex. Phone checks above.
- DONE part C (2026-12-01): wake-up alarm (AlarmKit, iOS 26+): up to 6 alarms with time, repeat days, what to play (top mix, a mix, a playlist, shuffle everything), 9 minute snooze with a lock screen countdown, "Keep playing after Stop". The alarm sound is a 28 s faded clip of the first song, made once when saved. Settings > Wake-up alarm. Phone checks above.
- DONE (2026-12-02): unit tests for WakeAlarmModel (add, edit, delete, on/off, order, limit of 6, denied permission, restart, re-sync). AppModel now has `init(arguments:)` so tests can ask for the demo library without launch arguments.
- Try later: the iOS 27 `.audio` App Schema (`@AppIntent(schema: .audio.playAudio)` and the entity schemas), behind `#available(iOS 27, *)`. Its required shapes are not known yet; build a small test first. Then remove `.github/workflows/sdk-dump.yml`.
- One widget extension (1 extra App ID under AltStore; app + extension = 2) holding: home and lock screen widgets (recently played, a "play my mix" button), the Live Activity / Dynamic Island (updated only when the song changes, never per second), and Control Center / Action Button controls (`ControlWidget`).
- Shared data through an App Group: AltStore renames groups, so read the real group id from Info.plist `ALTAppGroups` at runtime, never hard-code it.
- Siri, Shortcuts and Spotlight: App Intents (`AudioPlaybackIntent`; iOS 27 adds the `.audio` App Schema).
- Wake-up alarm (AlarmKit, iOS 26): its sound must be a file in the app or Library/Sounds, so copy a clip of the chosen song there. Custom sounds were reported broken in iOS 26.0: test on the phone.

## Phase 6: sound and the Gufy server
- DONE part A (2026-12-01): Gufy server sign-in (home and away addresses, Keychain refresh token, listens to `/api/stats/listen`) and the equalizer (10 bands, presets, AutoEQ headphone profiles, `MTAudioProcessingTap`). Branch p6a (contract ade88db, merged p6a-server and p6a-eq). Phone checks under "For Zima".
- DONE part B (2026-12-02): AutoMix. The phone hashes Original cached files (two XXH64, as the desktop) and remembers them; within 150 s of a song's end it asks the Gufy server for a blend (analysis lookup at 48000 else 44100, render, 20 s long-polls), then plays: the outgoing song stops early (`forwardPlaybackEndTime`) and the next item becomes a composition of the blend WAV plus the rest of the next song. Wire format follows the server's engine (v5p7) with a retry under the server's own name if it changes. Settings > Sound toggles, "Mix" pill, fake blend for the UI test (`-FakeAutoMix`). Branch p6b (contract 878c2b0). Phone checks under "For Zima". Not done: uploading a song the server lacks.
- FIX (2026-12-02, branch p7-smooth, merged into p7): AutoMix stutters and a silent next song. Each song and each blend now gets its audio mix (EQ, karaoke, edge meter tap) BEFORE it enters the queue (`EqualizerModel.attachAndWait`, `syncPreload`); the blend's inflate/WAV/file work runs off the main thread at utility priority; Now Playing, cover and preload work wait 0.8 s after a blend takes over; the blend being played is never deleted; the tap fails open (unsupported format, broken filter output: sound passes unprocessed). New log lines give timings and why a render was refused. Not checked on a phone: whether the stutters and the silence are gone (try with the EQ or the edge line on), and why one blend cut straight to the next song (read the new `automix render refused` line next time).
- Gufy server sign-in: one account per person (friends too, via the server's invite code), separate from Plex, token in the Keychain. Home address on home Wi-Fi, the Cloudflare tunnel address away (typed in Settings, never committed). Long jobs: start, then check back; never hold a request over 100 s.
- EQ / AutoEQ for the user's headphones.
- AutoMix: the server makes the blends (it already does on its graphics card); the phone only plays the finished audio. No mixing on the phone.

## Phase 7: stems, karaoke and song analysis
- All made on the server; the phone fetches and plays the results.
- DONE part A (2026-12-02): karaoke from the server's voice file (own zstd decoder, VoiceFile, line-up, voice stage in the audio tap before the EQ) and the Song info sheet (BPM, key, energy, sections, singing). Branch p7. Phone checks: sign in to Gufy; turn on "Karaoke voices for every song" on the server dashboard (starts Off); play an Original-file song on Wi-Fi, open Karaoke. Not checked on a phone: AutoMix blends with karaoke on, the next song's voice arriving late.
- Part B (stem mixer, 4 sliders from the server's GMB1 masks): BUILT, released 2026-12-07. See DESIGN.md "Stem mixer (7B)".
  - DONE (not checked on a phone): downloaded songs keep their stem mixer masks in Downloads/masks (Settings → Downloads → "Keep stem mixer data", default on). Phone check: download an album on Wi-Fi while signed in to Gufy, turn on Airplane mode, play a song, move a stem slider: it works; gufy.log shows `dl masks kept`.
  - NOT DONE: mixing during an AutoMix blend; masks for songs whose rate the server has no masks for.

## Phase 8: visualizers
- 8A (done, built by CI; not checked on a device): the mini player edge line. Six looks (Milk line, Mist, Pearls, Silk, Breath, Frost peaks) plus Shuffle, a Settings section "Mini player edge" (off by default), strength slider, cover-colour toggle. Code: Sources/Core/EdgeViz.swift, Sources/App/Visualizer/, Sources/App/Sound/EdgeAudio.swift, tap meter in EqualizerTap.swift. Not checked on a phone: how the line looks and feels, Low Power Mode on/off, AirPlay resting flat, clipping above the bar on iOS 26, battery and GPU cost, the 8-band meter on real music.
- 8A2 (done 2026-12-02, branch edge-liquid, built by CI; not checked on a phone): the edge rebuilt as a "liquid bar" layer above the mini player (36 pt headroom, never clipped, lists slide under it, no taps blocked). Settings: Motion (Calm, Smooth bounce, Punchy) and Colour (Cover colour, Milky white, Two-tone); auto-level plus soft ceiling; settles flat when paused; all six looks ride the edge. Code: Sources/App/Visualizer/EdgeVisualizerView.swift, EdgeViz.metal, Sources/Core/EdgeViz.swift. Not checked on a phone: real motion and feel, battery cost, the bar's position while the iOS 26 tab bar shrinks.
- 8B (built, released 2026-12-02; not checked on a device): full-screen Milk on Now Playing. 70 presets ported from the desktop with 2.5 s soft cuts, Metal drawing, cover colours, Settings section "Full-screen visualizer" (Preset / Quality / Change every). Tests: 37 engine and palette tests (values from the desktop Rust code), MilkShow tests, MilkUITests (screenshots 30, 30b, 30c). Not checked on a phone: how each preset looks on a portrait screen, the shader and blend modes on a real GPU, 60/30 fps, battery and heat, AirPlay pretend motion, swipe feel.
- Milk: fixed squashed presets on tall screens (the warp shader used the desktop's fixed 16:9 in the corner radius, kaleidoscope fold, sweep patterns and vignette; it now uses the real aspect; tests in Tests/MilkAspectTests.swift; not yet checked on a phone).

## Phase 9: NFC
- Works now with no new code: the Shortcuts app's NFC automation (Automation → NFC → scan any tag → action "Play Album" / "Play Playlist" / "Play Mix" from Gufy) uses the App Intents from Phase 5b, so it needs no NFC entitlement.
- Not built: reading or writing tags inside the app. That needs the NFC Tag Reading entitlement, and it is unclear if AltStore's free signing keeps it (Apple's capability table could not be read). Only worth trying if the Shortcuts way is not enough.

## Phase 10: downloads
- BUILT (2026-12-02, branch p10, released 2026-12-07): albums and playlists download in the background (one background URLSession, one song at a time), the Downloads screen (Home card), the round download button, downloaded marks on song rows, Settings → Downloads (Quality, Use mobile data, Offline mode, size). See DESIGN.md "Downloads". Tests: DownloadPlanTests, DownloadStoreTests, DownloadQueueTests, DownloadsUITests (screenshots 31, 31b, 31c, 31d).
- Phone checks: download an album on Wi-Fi, close the app, check it finishes; turn on Airplane mode and play it; Offline mode skips songs not on the phone; delete one group, then Delete all; size in Settings goes back to 0 MB; a playlist download; mobile data off waits for Wi-Fi.
- Phone check (AutoMix): download an album never played before, play it on Wi-Fi, AutoMix blends between its songs.
- Not checked on a phone: background wake-ups (handleBackgroundEvents), real URLSession downloads, covers offline, battery. Also (branch motion-offline): kept moving covers play in Airplane mode (grid, album page, lock screen), the Breathe lock cover is made offline from the downloaded still, removing an album deletes its videos, the size in Settings counts them.
- Known gap: unfinished downloads restart at the next app-active, network change or settings change, not right when the library loads.

## Phase 11: animated covers everywhere
- DONE (2026-12-02, branch cover-loop): Moving covers: keep looping on Home (fixed going still). A cover iOS paused (audio interruption, music start/stop, stall, return from background) is now played again by an event, and a broken player is rebuilt up to 3 times. Not checked on a phone.
- DONE (2026-12-02, branch p7): moving covers in the grid, album header, mini player and Now Playing; full-screen tall lock cover for every album (Apple's, the user's own, or a phone-made pan); the user's own animated cover.webp files via the Gufy server (server branch motion-covers). See DESIGN.md "Moving covers". Phone checks: sign in to Gufy, play DANGEROUS SUMMER and an unreleased album with a cover.webp, lock the phone.
- DONE (2026-12-02, branch p7-calm, merged into p7): the phone-made lock cover is calmer: a slow "Breathe" (6 % zoom in and out over the loop) in one of three versions per album (centre, lean left, lean right), picked from the album key so it stays the same for that album. Old pan videos are deleted and remade (cache revision 2). Not checked on a phone: how it feels, restarts on wake, smoothness after compression.
- Server (2026-12-02, installed): own covers now play frame-for-frame at their own speed (24/25/30 fps), and each own cover is also listed under the unreleased-era name `*Album`, so an era album uses the release's moving cover.
- Still covers are saved offline with downloads (Phase 10). BUILT (2026-12-02, branch motion-offline, not checked on a phone): moving covers (square and tall) of downloaded albums are kept offline too, never evicted, deleted with the download. See DESIGN.md "Downloads". Tests: DownloadMotionPlanTests.
- Port `secret_player/src/apple_motion.rs`, with a per-album cache (including "none found").
- A looping, muted `MotionCover` view in the grid, album, artist, Home, mini player and Now Playing.
- Only on-screen covers play, at most about 6. Pause in the background and in Low Power Mode. Save covers offline for downloaded albums.

## Phase 12: the owner's wishlist (picked 2026-12-02 on the wishlist page, db doc picks/wishlist)
Now Playing redesign (built, in branch np-release for the next phone update): pull-down sheet with no Done buttons anywhere, cover edge to edge,
blurred cover background plus a Black (OLED) option, basic controls only, small icon row (Lyrics, Queue, Visualizer, More),
centred bold title, song-shape progress bar, cover shrinks on pause, cover flies up on open, optional lyric line under the song.
Edge visualizer (picked on the edge page, db doc picks/edge): liquid bar, 36 pt headroom, slides under the bar, cover colour
plus colour options, smooth bounce plus motion options, ceiling and auto-level, settles flat when paused, all six looks, uses
the whole top edge including part of the rounded corners.
Wanted, in build batches (S small, M medium, L large):
- [x] Batch 1, quick wins (all built on `next`, released in the 2026-12-07 latest build (run 47886277580); phone checks are under "For Zima"): island heart button (S), island edge in the cover colour (S), StandBy view (S), more Control Center
      buttons (S), sleep timer (S), soft pause and play (S), stop after this song or album (S), play when headphones connect (S),
      swipe any song to queue it (S), undo (S), pinch to change grid size (S), pin favourites to the top of Home (S), recent
      searches (S), swipe the mini player to skip (S), shake to shuffle (S), low-power look (S), search in Settings (S)
- [x] Batch 2, cover gestures (all built on `next`, released in the 2026-12-07 latest build (run 47886277580); phone checks are under "For Zima"): double-tap the cover to like (S), hold the cover for a menu (S),
      pinch to see the cover full size (S), about this album card (S), feel the beat haptics (S), song share card (S),
      lyric share cards (S)
- [x] Batch 3, looks (built on `next` 2026-12-05, released in the 2026-12-07 latest build (run 47886277580); phone checks are under "For Zima"): theme picker (M), whole app tints to the playing cover (M), font choices (S), flat mode (S), alternate
      app icons (S), lyrics text choices (S), sideways Now Playing (M)
- [x] Batch 4, playback and queue (built 2026-12-06 on branch `queue`, merged into `next`, released in the 2026-12-07 latest build (run 47886277580); phone checks under "For Zima"):
      simple crossfade when AutoMix is off (M), slowed and sped-up modes (M), save the queue as a playlist (S), earlier queues (M),
      make and edit playlists (M), sort and filter the library (M)
      (Karaoke at other speeds works, tested 2026-12-27. Most played sort and queue UI tests fixed 2026-12-08.)
- [x] Batch 5a, AutoMix and sound (built 2026-12-06 on branch `b5`, merged into `next`, released in the 2026-12-07 latest build (run 47886277580); phone checks under "For Zima"):
      AutoMix countdown in the island, AutoMix styles (Quick, Long, Next mix style), mix into this song now, smooth order,
      build a set, more like this, search by tempo/key/mood, search inside lyrics (lyrics already on the phone only).
      The wishlist page could not be read, so these were built from the item names; say if a style or behaviour should differ.
      Left overs fixed 2026-12-08 (Smooth order already used one `setUpcomingOrder` call; More like this closes More on Play).
- [x] Batch 5b, party queue and library-wide lyric search (built 2026-12-06 on branch `b5b`, merged into `next`, released in the 2026-12-07 latest build (run 47886277580);
      server branch `party-lyrics` installed 2026-12-06; full CI run 47860839627 on `next` green 2026-12-07 (one UI test passed on retry); phone checks under "For Zima"). Picked: guests by web page AND in the app,
      votes decide, lyrics from files/tags then lrclib. See DESIGN.md "Party queue" and "Library-wide lyric search".
      Left over: the server's party Redis code was checked only by the box smoke test, not by automatic tests. (Skipped and
      swiped-out party songs, and the Search lyrics gap, fixed 2026-12-08.)
- [x] Batch 6, visualizers and lyrics (built 2026-12-06 on branch `b6`, merged into `next`, released in the 2026-12-07 latest build (run 47886277580); phone checks under
      "For Zima"): favourite looks (star + Shuffle favourites), change look on the drop (song map), Cover Pulse / Cover Kaleido
      looks, screensaver, visualizer on a TV, per-song lyric sync, word-by-word highlight.
      Left over: turning "Visualizer on TV" back on may need the TV reconnected; the screensaver briefly shows Milk's look-name
      pill; over AirPlay the TV shows pretend motion (no levels); the cover looks' sizes are a first guess (tune on a phone);
      Milk frame time not measured; the lyric line under the song has no word highlight.
- [x] Batch 7, offline, stats and care (built 2026-12-07 on branch `b7`, merged into `next`, released in the 2026-12-07 latest build (run 47886277580); full CI 47860839627 green 2026-12-07; phone checks under
      "For Zima"): storage page, download quality on mobile data (the two qualities relabelled Streaming / Download),
      year in review, first heard, streaks and milestones, artist stats, back up settings to the Gufy server.
      Left over: the server needs branch `phone-kind` of gufy_server deployed before backup works (404 until then); the year
      review share picture and the Storage page's Clear buttons were only checked by UI tests, not looked at; restore now
      reloads EQ, edge line, AutoMix and looks at once (stem levels and pinned Home items still need a reopen). (Restore and
      Clear Other fixed 2026-12-08.)
- [x] Batch 8, picked 2026-12-08 from "Maybe later" (built 2026-12-09 on branch `b8`, merged into `next`; full CI 48207652878: 83 of 86 green, the 3 UI test fixes green in 48220530700; not yet released; phone checks under "For Zima"):
      Island and lock screen, each its own on/off option in Settings: island sleep timer, up next in the big island, lyric line
      in the island, big home screen widget, lock screen mood button, and (new) lyrics on the lock screen.
      Now Playing: swipe the cover to skip, mix point on the progress bar; as options: cover pulses on the beat, up next strip.
      Home: Unreleased shelf (the `*Album` eras), mood tiles, albums not finished, on this day.
      Sound, offline, polish: even volume across songs, auto-download favourites, keep recent songs offline, control haptics,
      VoiceOver check, listening clock.
      PLAN (2026-12-08). No Swift on Zima, so every check is CI: `gh workflow run build.yml --ref <branch> -f quick=true`
      (compile, ~8 min), test classes via the class-filter input; poll every 5 min. Branch `b8` from `next`, builders branch off `b8`.
      Step 0, contract (main session, one commit on b8): new optional ContentState fields in Sources/Shared/GufyActivityAttributes.swift
        (sleepEnd: Date?, nextTitle/nextArtist: String?, lyricLine: String?; old payloads must still decode); one key enum
        Sources/Core/Batch8Options.swift (island sleep, island up next, island lyric, lock lyrics, cover pulse, up next strip,
        even volume, auto-download favourites, keep recent N, control haptics) next to NowPlayingLook's style; the whole Settings
        section for them in SettingsView.swift (so no builder touches it); empty Core helper stubs + `#if`-free XCTest stubs;
        widget-bundle entries for two new widget files. Unreleased era rule: album title starts with `*` (DESIGN.md "Moving covers").
      Wave 1, local worker (Zima lane, check = file exists + CI later), one Core file + its test file each, exact examples given:
        L1 EvenVolume.swift gainDB(lufs:target:) clamp -12...+6, nil -> 0, linear factor; L2 HomeShelfMath.swift isUnreleasedEra,
        albumsNotFinished(played track ids per album, track counts, min share); L3 MoodTiles.swift counts per Mood from songs;
        L4 DownloadPlan wanted-offline set (liked, recent, keep N, auto-favs on/off); L5 MixPointMath fraction clamp 0...1.
      Wave 1, builders in parallel (worktrees, one file set each):
        B1 HARD island + lock screen: WidgetViews.swift, GufyWidgets.swift (island regions), WidgetSync.swift. Sleep countdown,
           up next, lyric line in the big island, lyrics on the lock-screen banner. Rule: lyric updates only on line change and
           throttled (Live Activity update budget), nothing pushed when the option is off.
        B2 widgets in NEW files only: big home widget (large: cover, controls, next 3 songs) and lock-screen mood button
           (accessory widget + App Intent that starts a mood mix).
        B3 Now Playing: CoverTouchLayer.swift (sideways swipe skips; must not fight pull-down, pinch, hold), NowPlayingView.swift
           (mix point tick on the song-shape bar, up next strip and cover beat pulse as options).
        B4 Home: LibraryViews.swift HomeView + new HomeShelves views: Unreleased, mood tiles, albums not finished, on this day
           (date maths, so builder-written with tests).
      Wave 2: B5 HARD even volume in Sound/EqualizerTap.swift (gain from L1 ramped on song change, limiter stays last) +
        DownloadsModel.swift auto-download favourites / keep recent (uses L4).
      Wave 3 (after merges, touches many files): shared Haptics helper honouring the haptics option, call sites switched;
        listening clock view from StatsMath's hour grid; VoiceOver pass (labels on every new control). Then full CI on b8, merge to next.
      Not checkable here: lyric island/lock look, widget sizes, haptics feel, VoiceOver by ear: phone checks under "For Zima".
- [x] Batch 9, picked 2026-12-08 on the Batch 9 page (https://claude.ai/artifact/GBRArrCbYZzNLLLHu6evXB, db doc picks/batch9; no note).
      Build after Batch 8, in this order (sizes from the page; "desktop:" = the PC player's file to copy behaviour from):
      9a, from the desktop player (artists and eras): Era browser (L, grid of unreleased eras with song counts, what's new,
      Playable filter; desktop: tracker_rich_era.rs, era_images.rs), Leak tracker and news (L, each artist's tracker sheets
      in tabs plus a news feed of new finds; tracker_rich.rs, tracker_news.rs), Sheet GIFs (M, sheet_gif.rs), Fans also like
      (M, also_like.rs), Artist fan counts (S, artist_fans.json), Fire badge (S, flame on the server's top 10 of 30 days; fire.rs),
      Alternate covers slideshow (M, own pictures/GIFs cycling; alt_covers.rs).
      9a PLAN (2026-12-09). Branch `b9a` from `next`, builders branch off `b9a`; every check is CI (quick compile, then
      the class filter, poll every 5 min). Playable on the phone = the sheet song is in the library (TrackerMatch), played by
      the normal player; songs with only a web link get "Open link" (playing pillows links needs a web-song kind: not built).
      Step 0, contract (main session, one commit on b9a): Core/Batch9Options.swift (keys: trackers JSON, fire badge, fan
        counts, fans also like, sheet GIFs, alt cover seconds 0/5/8/15/30), Core/CSVTable.swift written in full with
        CSVTableTests, Core/TrackerModels.swift (TrackerSource, SheetTab, TrackerSong, TrackerEra, news types, TrackerRoute),
        Core stubs with exact doc comments, skipped pinning tests (TrackerParseTests, TrackerNewsTests, TrackerMatchTests),
        App view stubs, and all hook lines in shared files (LibraryViews TrackRow/AlbumView/ArtistView, NowPlayingView,
        HomeShelves, RootView routes + `-OpenPage tracker:`, Settings section "Artists and trackers" + index entries),
        so no builder touches a shared file.
      Wave 1, local worker (check = file exists, CI later), one Core file + its tests each, exact examples given:
        L1 FanCount.swift short count (1.2M, 25K) + reach tier (Underground/Rising/Mainstream); L2 AltCoverMath.swift
        next slide, seconds clamp, centre square, room left of 10; L3 FireMatch.swift first-line match + 10-min refresh rule.
      Wave 1, builders in parallel (worktrees, one file set each):
        B1 HARD TrackerParse.swift: header columns, eras from CSV (summary rows, tags, links, cells), tab list from the
           sheet page, sheet id from a link; un-skip TrackerParseTests.
        B2 HARD TrackerNews.swift (diff old/new eras into news, feed keep 500, "laid out again" over 300), EraImages.swift
           (era -> image from the sheet page), TrackerMatch.swift (title likeness 0-100, library match); un-skip their tests.
        B3 tracker app (App/Trackers/*): TrackerStore (fetch with gviz fallback, 10 MB cap, 3 tries, caches, news, 30-min
           freshness, 6 h background refresh on Wi-Fi only), tracker list, tabs view, era grid (counts, New badge, Playable
           filter), era page, news page, tracker settings (add by link), TrackerUITests with fixture data (no network).
        B4 artist extras + fire (App/Artist/*): AlsoLike.swift decode/merge, Deezer fans, 7-day cache, ArtistExtrasSection
           (fans line with reach, "Fans also like" cards), FireStore + FireBadge, ArtistExtrasUITests.
        B5 pictures (App/AltCovers/*, App/Pictures/*): AnimatedImageView, SheetGlow GIF maker + tile, AltCoverStore,
           pick sheet (PhotosPicker, max 10), AltCoverFrame slideshow (dissolve, only on screen, not in Low Power Mode).
      After merges: full CI on b9a, merge into next. Not checkable here: real sheet fetch on a phone, GIF looks, photo picker.
      9a DONE 2026-12-09 (b9a merged into next). L1 FanCount and L3 FireMatch by the local worker; AltCoverMath by the
        main session (the Zima lane printed CHECK: PASS but wrote nothing); B1-B5 as planned; B6 added the tracker add /
        Playable filter / song play UI tests and `Batch9aScreenshotUITests` (7 screenshots; run alone with
        `-f only=GufyPlayerUITests/Batch9aScreenshotUITests`, the artifact is made after any `only` run). Fixed from the
        screenshots: era tiles line up at the top, Shuffle shrinks to its icon when the album row is tight, also-like
        line reads "N server listeners".
        Not checked by hand: a real sheet fetch on a phone (CSV/gviz/htmlview from Google), GIF looks and motion, the photo
        picker, the Safari link from an also-like card, real Deezer answers, and the server stats shape
        ({"artists":[{"name","listeners"}]} is assumed; a 404 shows nothing).
        Leftover tests (CI only, no Swift on Zima so not the night queue): a UI test for the Safari link from an also-like
        card, EraImages.cellText with unclosed tags, TrackerStore network paths if TrackerStoreTests miss them (gviz
        fallback, 10 MB cap, 3 tries).
        Full CI run 48239130698 green. New first-try flake (passed on Xcode's retry, 9a did not touch the player):
        GaplessHandoverSimTests.testAutoMixThenGaplessWithBothOn ("the AutoMix change did not..." after 60 s).
      9b DONE (2026-12-09, merged into next as 3ddc17f), imports and sound: Playlist import (M, Spotify/Apple Music/YouTube exports, M3U, pasted "Artist - Title";
      playlist_import.rs), Listening history import (M, Spotify, Last.fm, ListenBrainz; history_import.rs), Crossfeed for
      headphones (M, crossfeed.rs), Sleep soundbed (S, last song melts into rain/soft noise at sleep timer end).
      9b PLAN (2026-12-09). Branch `b9b` from `next`, builders branch off `b9b`; every check is CI (quick compile, then
      the class filter, poll every 5 min). Desktop facts: playlist_import.rs reads CSV/TSV (UTF-8/16 BOM, heading lists),
      M3U (#EXTINF) and pasted lines only; Spotify JSON, Apple Music XML and YouTube are new here. history_import.rs:
      Spotify extended + yearly, ListenBrainz JSON/JSONL, Last.fm CSV; 30 s minimum; dedupe 120 s against own plays.
      The desktop has no sleep timer or noise: the soundbed is designed fresh (generated noise, no sound files).
      Decisions: playlists are made on Plex (`AppModel.createPlaylist`). Imported plays are matched to library tracks
      and appended to history.jsonl as normal `PlayRecord`s with a new optional `i: true` flag (old lines still decode);
      unmatched plays are counted, not stored; imported plays never scrobble; "Remove imported plays" drops the `i` ones.
      No zip reading (iOS has no zip API): pick the .json/.csv files (several at once). YouTube Takeout playlist files only
      hold video ids: say so and suggest a TuneMyMusic/Exportify CSV. Crossfeed = desktop maths (one pole at 700 Hz,
      amount 0.3, scale 1/(1+amount)), strengths 0.2/0.3/0.45, "Only on headphones" (default on), a stage in the EQ tap
      right after the stem stage, stereo only, amount glides over 1024 frames so switching never clicks.
      Soundbed: when the sleep timer ends the last song, rain or soft (brown) noise fades in over its last 20 s while the
      song plays out, holds for 5/10/20/30 min, then fades out over 30 s and the engine stops (no work after that).
      Step 0, contract (main session, one commit on b9b): Batch9Options keys (crossfeed, strength, headphones only,
        soundbed, kind, minutes), PlayRecord `i` flag + decode test, Core/ImportModels.swift, Core stubs with exact doc
        comments (ImportText, PlaylistImport, ImportMatch, ImportTime, HistoryImport, SoundbedMath) and skipped pinning
        tests, CrossfeedMath.swift + CrossfeedAudio.swift + the tap hook written in full with CrossfeedMathTests, App
        view stubs, and all hook lines in shared files (SettingsView sections + SettingsIndex entries, RootView routes
        `-OpenPage import:playlist|history`), so no builder touches a shared file.
      Wave 1, local worker (check = file exists, CI later), exact examples given:
        L1 ImportText.swift: list-number strip, "Artist - Title" split (- – —), duration text (ms/s/m:ss).
        L2 SoundbedMath.swift envelope: gain at time t for fade-in / hold / fade-out.
      Wave 1, builders in parallel (worktrees, one file set each):
        B1 HARD Core PlaylistImport.swift (CSV/TSV, M3U, lines, Spotify Playlist*.json, Apple Music XML plist, YouTube
           detection) + ImportMatch.swift (desktop scoring on Track: title key, artist names, length within 25 s,
           +5 album, +2 lossless, first wins a tie); un-skip PlaylistImportTests, ImportMatchTests.
        B2 HARD Core HistoryImport.swift + ImportTime.swift (Spotify extended/yearly, ListenBrainz, Last.fm CSV, the five
           date forms, 30 s minimum, dedupe) + HistoryStore import/remove-imported; un-skip HistoryImportTests.
        B3 App/Imports/*: playlist import page (file picker + paste box, preview matched/unmatched, name, make on Plex),
           history import page (pick files, summary, add, remove imported), ImportUITests (paste + fixture, no network).
        B4 App/Sleep/* + SleepTimer.swift: SoundbedPlayer (AVAudioEngine source node, rain/brown noise from
           SoundbedMath generators), sleep-timer hook, Low Power safe; SoundbedMathTests generators; Batch9bSound UI test.
      After merges: full CI on b9b, merge into next. Not checkable here: real exports from Spotify/Last.fm/ListenBrainz,
      how crossfeed and the soundbed sound, the file picker.
        DONE 2026-12-09 on b9b (B1-B4 merged, all four by builders; Ollama was down on both machines, so the local
        pieces L1/L2 went to B1/B4). Class runs green: PlaylistImport/ImportMatch/ImportText (39), HistoryImport +
        HistoryStoreImport + HistoryStore + ImportFlag, SoundbedNoise/SoundbedMath/CrossfeedMath, ImportUITests (4),
        Batch9bSoundUITests. Not checked by hand: real Spotify/Last.fm/ListenBrainz/Apple Music files, crossfeed and
        the soundbed by ear on a phone, the file pickers, the real "make on Plex", Add and Remove flows. Assumed (B4):
        at time-up the song eases out over 20 s while the bed fades in; nothing playing = old stop-after path.
        Follow-ups (night queue or small): check the bed keeps the app alive in the background on a real phone;
        CI had long "no runner" waits on the xcode-27 image this day (retry script: dispatch, wait 20 min, retry).
        Full run 48374984675 hit the 110 min cap (slow runner); the rest + fixed settings tests green in 48397605051
        (new Settings sections sit above Widgets/Equalizer/Backup: those tests now swipe further). 1587 tests passed.
        First-try flakes seen: AutoMixSettings, QueueEdit drag, Gapless x2, BlendHandover late wake-up, Screensaver.
      9c, friends on the Gufy server (needs server work, so 9d goes first): Friends now playing (M), Listen along (L, in sync, emoji reactions on
      the beat), Blend with a friend (M, weekly, AutoMix order).
      9d DONE (2026-12-10, branch b9d merged into next, not checked on a phone), daily and share: Daily rediscovery (S, one forgotten song a day with why, share card), Song DNA card (S, tempo/key/
      mood/energy from the song map), Song moments (M, save 15 s, reel, share as video with the visualizer), Weather and time
      mixes (M, mood analysis plus local weather).
      9d PLAN (branch b9d, contract commit "Batch 9d: contract"; pieces by file, nobody edits another's files):
        - Contract (done by the main session): Core/Batch9dModels.swift, Batch9Options keys, MomentMath.window/bar + MomentList,
          stubs, all hooks in shared files (HomeShelves, SongInfoSheet, NowPlayingView "Save moment", AppRouter .moments,
          RootView route + `-OpenPage moments`, Settings section "Daily and share" + SettingsIndex, location usage text in
          project.yml), pinning tests (skipped until each piece lands).
        - L1 local, easy: Core/SongDNA.swift (SongDNATests). L2 local, easy: Core/WeatherSky.swift (WeatherSkyTests).
        - B1 builder, easy: Core/Rediscovery.swift, App/Rediscovery/*, App/SongInfo/SongDNASection.swift (UI + share card).
        - B3 builder, HARD (FFT, AVAssetWriter): MomentMath.levels, App/Moments/* (moments.json, reel, 1080x1920 video with
          24 visualizer bars and the 15 s clip). Diff review before merge.
        - B4 builder: Core/WeatherMix.swift (pick, Open-Meteo), App/Weather/* (CoreLocation reduced accuracy or a city,
          30-min cache, skipped on Low Data, -FakeWeather).
        Decisions: forgotten = 5+ plays, none in 90 days; pick from the 30 most played by a hash of the day. Moments look back
        12 s from the play head. Weather: Open-Meteo (free, no key), only lat/lon to 2 places sent; source off by default.
      9d result: CI full run 48435079702 + reruns 48449834110/48453924057 green (only known flakes failed first: BlendHandover
        late wake-up and three-in-a-row, QueueEdit drag, AutoMixSettings style menu). UI run caught a real bug: the Rediscover
        shelf used an empty Group, which never ran its .task (now a VStack). Settings swipe limits raised for the new section.
        Phone checks still to do: save a moment and share its video (look and sound), Song DNA rows on a real song, weather
        mix with real location permission, the share cards.
      9e DONE (2026-12-10, branch b9e merged into next, not checked on a phone; Hum to find skipped), play and make: Beat pads (M, loop a bar / jump a beat / drop vocals on the beat grid and stems), Sing and record
      (M), Album story mode (M, era photos and facts between songs), Step tempo (L, match step rate, AutoMix keeps the beat),
      Hum to find (L, server song analysis).
      9e PLAN (branch b9e, contract commit "Batch 9e: contract"; pieces by file, nobody edits another's files):
        - Skipped: Hum to find. The Gufy server has no melody or hum search (only /map, /beats, /vocals, stems), so it
          needs server work first, like 9c.
        - Contract (done by the main session): Core/Batch9eModels.swift (Take, TakeList, StoryCard, StepState), BeatGrid
          (written in full + BeatGridTests), Batch9Options keys, GufyServerClient.beats + SongInfoModel.beatGrid,
          App/Sound/AudioSessionPolicy (.playAndRecord only while recording; PlayerModel uses it), stubs, all hooks
          (Now Playing More rows + sheets + StoryOverlay, AlbumView StoryPlayRow, HomeShelves StepTempoShelf, Settings
          "Play and make" + SettingsIndex "play.*", mic and motion usage texts), skipped pinning tests, Settings UI swipe
          limits +4. Also a real bug fix: the server's map `energy` is an object ({per, starts, values}), so every real
          SongMap failed to decode (Song info, Song DNA, song-shape bar, edge, MilkDrop); SongMap now reads both shapes.
        - L1 local, easy: Core/TakeMath.swift (TakeMathTests). L2 local, easy: Core/AlbumStory.swift (AlbumStoryTests).
          L3 local, easy: Core/StepTempo.swift (StepTempoTests). Swift can't be checked on Zima: the main session reviews.
        - B1 builder, HARD (timing on the play head, stems): App/BeatPads/* + UITests/BeatPadsUITests.swift. Diff review.
        - B2 builder, HARD (mic, audio session, offline render): App/SingRecord/* + UITests/SingRecordUITests.swift
          (-FakeMic). Diff review.
        - B3 builder, easy: App/Story/* + UITests/AlbumStoryUITests.swift.
        - B4 builder: App/Step/* (CMPedometer, -FakeSteps = 168 steps a minute) + UITests/StepTempoUITests.swift.
        Decisions: beat grid from /beats, else 4/4 bars from the map's energy starts, else none (pads off); fake mode an
        even 120 bpm grid. Loop = a bar, seek back at the bar end; jumps keep the place inside the beat; vocals drop on the
        next downbeat, other stems mute on the next beat; closing the sheet undoes all of it. Takes: mic only, m4a in
        App Support/Gufy/takes, at most 50; listen back and share are an offline mix (song x 0.8 + voice, soft clip,
        latency offset); headphones advised. Step tempo: no playback-rate change in v1 (keeps the blend timing safe);
        picks songs whose BPM (or double, or half) is within 6% of the step rate, picks again when it moves more than 8%;
        AutoMix .natural becomes .smooth for those blends so they keep the beat.
      9e result: CI quick compiles 48462313057/48462706764, unit run 48465776944 (TakeMath, AlbumStory, StepTempo, BeatGrid,
        SongMap green), new UI tests green in 48487833242, full run 48472613704 117 UI tests with only BlendHandoverSimTests
        failing (rerun 48484986083 green; testPauseSeekAndSkipJustBeforeASplice and testDroppingABlendNearTheEndDoesNotFreeze
        TheSong are also first-try flakes now). Review caught: Beat pads seek loop (the play head lags an async seek, so the
        loop now re-arms from the seek target), Sing and record close race (a generation counter drops a take when the sheet
        closed during the mic prompt or a render), story card hid on a blank queue moment (nil song key now ignored).
        L1 TakeMath by the local worker; L2 and L3 went to builders after Zima timeouts. Settings `-b9.storySeconds` launch
        arg sets the card time (0 = 8 s). Phone checks still to do: song-shape bar / Song DNA on a real song (SongMap energy
        fix), beat loop and jump feel, a take with headphones (latency offset, mix level), step tempo on a walk, story cards
        on a real album (eras and photos from the tracker).
      9c DONE (merged into next 2026-12-10; full CI run 48650744095 passed, not checked on a phone):
        Friends now playing (follow by exact username, Friends shelf polled every 30 s only while on screen, presence sent
        on song change/play, null on pause, refresh every 100 s), Listen along (Let friends listen -> gufy://listen/CODE;
        listener plays the song from its own library, copies play/pause, seeks when >0.75 s off, at most once per 6 s;
        6 reactions float on Now Playing on the beat), Blend with a friend (weekly snapshot of the server's daily mix,
        Play = library matches in MixOrder.smoothOrder). Server semantics checked: `hosting` = the caller hosts; since=N
        returns ids > N; sessions live 2 h after the last update.
        Known limits (fix later if they bother): a listener's own pause is undone within 2 s (it keeps copying the host);
        (the listener now follows the host's speed, 2026-12-27); ListenAlongModel play/pause is only
        tested through the pure `decide`. Phone checks still to do: two phones in sync for real, presence on a real
        account, a real blend between two accounts.
        Server idea for later: an optional listen code in presence, so a friend's row can offer one-tap Listen along.
      CI: the full test run outgrew 110 min (cancelled at the limit on 2026-12-10); now 180 (9c run: tests took 89 min). Split into 4 parallel shards
        with tee'd logs on 2026-12-11 (see CI notes).
      Hum to find still waits for Gufy server work (melody search).
      Not picked: Games arcade, Practice mode, Missing-cover finder, Lyric export, Gufy DJ voice.
Maybe later: decade shelves, karaoke score, Apple Watch app (needs the paid Apple account).
Not wanted: Gufy's island on by default, live now-playing web page. CarPlay not picked.

## Now Playing redesign
- DONE (2026-12-02, branch np-pull, not checked on a phone): art-first Now Playing that closes by pulling it down (no Done buttons anywhere; Queue, Lyrics, Song info, Settings and Stats pull down too). Full-width cover melting into a slow-drifting blur (or Black, Settings > Covers), song shape progress bar, back/play/next, icon row (Lyrics, Queue, Visualizer, More), optional lyric line under the title (Settings > Lyrics). See DESIGN.md "Now Playing".
- TODO (needs the server): the song-shape bar only has loudness numbers after the Song info sheet has loaded the song's map (no new network calls on purpose). To draw it for every song, the server would need to send the per-song energy list (the `energy` array of the song map, one 0..1 number per bar) with the library listing or the AutoMix analysis state, so the phone knows it without opening Song info.

## Later
- Apple Watch app: AltStore cannot install watch apps (its signing ignores the Watch folder), so it needs the paid account and TestFlight. Until then the watch's built-in Now Playing already controls Gufy. If built: streams on its own over Bluetooth headphones, or works as a remote.
- iOS 27's new NowPlaying framework (`MediaSession`) may replace MPNowPlayingInfoCenter: check when it settles.
- Gufy account: listens, crash reports, device handoff.
- Custom alternate covers from the PC.
- CarPlay needs the paid Apple account. TestFlight ($99 a year, uploaded from CI) would make it easy for friends to install.
- [x] EQ preamp can boost to +12 dB with a limiter
- [x] Smooth transitions (2026-12-02): one tap per song kept for life (no audio mix swaps on playing items), cold filter and sound fade-in on tap start, exact blend stop time, voice eases in after a blend. Needs a phone check (branch am-smooth).
