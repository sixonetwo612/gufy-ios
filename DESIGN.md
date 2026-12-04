# Gufy for iPhone — design

A native iPhone app for the Gufy music player, built for free with no Mac.

## How it is built and installed
- **Language:** Swift + SwiftUI. The Xcode project is generated from `project.yml` by XcodeGen, so it can be edited on Windows.
- **Build:** GitHub Actions on a macOS runner (this repo is public, so the builds are free). Each push does the following:
  1. secret scan (gitleaks)
  2. unit tests + UI tests on an iPhone simulator
  3. a screenshot of each screen, uploaded as the `screenshots` artifact
  4. an unsigned `GufyPlayer.ipa`, uploaded to the GitHub Release `latest`
- **Install:** AltStore on the iPhone, with AltServer on the Windows PC, signs the IPA with a free Apple ID. Apps signed this way last 7 days. AltStore refreshes them over home Wi-Fi while AltServer runs. A free account allows 3 apps, AltStore included.
- **Never commit secrets.** No tokens, passwords, emails or addresses go in the repo, because it is public. Plex and Gufy tokens live only in the phone's Keychain. Test fixtures are scrubbed samples.

## Where things come from
- **Music:** straight from the user's Plex server, as the desktop player does. Port the logic from the desktop player's `src/plex.rs` (in `secret_player`):
  - PIN sign-in through plex.tv: `start_pin`, `poll_pin`
  - picking a server: `servers_with_machines`, `listed_server`
  - library: `music_sections`, `tracks` (paged 200 at a time), `parse_track`, `playlists`
  - covers: `thumbnail`, `large_cover`
  - playback: `stream_url` (original file), `transcode_url` (smaller, for mobile data)
- **Animated covers:** found the same way as the desktop's `src/apple_motion.rs`:
  1. search iTunes for the album
  2. load its music.apple.com page
  3. take the `.m3u8` (HLS) video from the page
  The iPhone plays HLS directly with AVPlayer, so there's no re-encoding.
- **Gufy server** (the user's own gufy_server): an account for listens (`/api/stats/listen`) from Phase 6, AutoMix later. Its addresses are typed in Settings, never committed.

## Code layout
- `Sources/Core`: pure logic (Plex client, library cache, queue, motion-cover finder, log). Unit-tested.
- `Sources/App`: SwiftUI screens, the audio engine, lock-screen controls.
- `Tests/`, `UITests/`: UI tests attach a screenshot of each screen. That's how the screens are checked without a Mac.

## Decisions
- **No Rust in the app.** The desktop code relies on iced, rodio and Windows APIs. Porting the small amount of logic to Swift is simpler than cross-compiling.
- **Playback engine:** AVQueuePlayer. The next song is fetched into a cache ahead of time. Switch to AVAudioEngine only if a gapless album shows audible gaps.
- **Downloads:** background URLSession, which keeps going when the app is closed. Covers are downloaded with AVAssetDownloadURLSession.
- **Animated covers:** only covers that are on screen play, at most 6 at once. All of them pause in the background and in Low Power Mode. The lock screen moves too on iOS 26 (see "Moving covers" and "Lock screen artwork").
- **The local worker can't check Swift work.** It can only be compiled on GitHub's Macs, so code goes to `builder` or the Zima box, and the check is the CI run.

## Performance and battery (a standing rule)
The user wants this app as fast and as easy on the battery as possible, always. Every change is judged by this, and every phase ends with a check of it.
- **Radio time is the biggest cost.** Fetch in short bursts, then let the radio sleep: download a whole song (and the next one) to a disk cache in one go and play from the file, instead of trickling a stream for the length of the song. One shared URLSession (HTTP/2, keep-alive). Honour Low Data Mode and mobile data: use the transcode quality there.
- **No work while idle.** No timers or polling when nothing is happening. Progress updates (about 2 per second) only while a progress bar is on screen. Now Playing info on the lock screen is set when something changes (song, play/pause, seek), not every second.
- **Main thread stays free.** JSON decoding, grouping, search and image decoding run off the main thread. Views never recompute library grouping in `body`.
- **Images:** ask Plex's photo transcoder for the exact pixel size shown, decode with ImageIO downsampling, keep a memory cache with a size limit plus a disk cache. No full-size covers in lists.
- **Lists:** `List`/`LazyVGrid`/`LazyVStack` only, with stable ids.
- **Animations:** only Apple's standard ones; nothing animates continuously. Animated covers (phase 5) follow their own limits above.
- **Network changes are events:** use NWPathMonitor to re-pick the server address (home vs internet) when the network changes, never a timer.
- **Measure:** CI runs XCTest performance tests (`XCTCPUMetric`, `XCTMemoryMetric`, `XCTClockMetric`) for library load, grouping, search and scrolling with a large fake library (20,000 songs), and the numbers are written to the log so they can be compared between builds.

## Lock screen artwork
Goal: the lock screen looks like Apple Music on iOS 26: tap the cover and it fills the screen, and moves when Apple has a motion cover for the album. Everything new is behind `if #available(iOS 26.0, *)`; iOS 18 still gets the normal cover.
- **Still picture:** about 1400 px (`LockScreenStill.side`), fetched from Plex's photo transcoder, decoded with ImageIO downsampling off the main thread. Only the current album's picture is held in memory (songs of one album share it, so changing song within an album loads nothing).
- **Motion cover (iOS 26):** `MPMediaItemAnimatedArtwork` for the 3:4 key (full-screen lock screen) and the 1:1 key, only for keys listed in `MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys`. The artwork ID is the album id plus the shape, so iOS asks once per album. The preview image is the still, cropped to the shape, from memory.
- **Prefetched, once per album:** iOS only plays video that is already a local file, and never called our handler when the download was inside it. So `LockScreenMotion.prepare` downloads the video (cache first, Low Data Mode refused) when an album starts, checks its shape (`aspectFits`, within 0.06 of 3:4 or 1:1), grabs its first frame for the preview image, and only then attaches the `MPMediaItemAnimatedArtwork` (a second `publishNowPlaying`; the still is published first). The video handler just returns the local file. No timer.
- **Finding the video:** `AppleMotion` (Sources/Core, ported from secret_player's `apple_motion.rs`): the store's public search finds the album page (same artist and same plain name), the page's `motionDetailTall` / `motionDetailSquare` give an `.m3u8` address. No Apple Music sign-in or token; only Apple's own HTTPS addresses are asked for.
- **Getting a local file:** the master playlist is read, the smallest H.264 variant at least as big as the requested size is chosen, and its fMP4 init piece plus media pieces are downloaded one by one into ONE `.mp4` file. Chosen over `AVAssetDownloadURLSession` because the result is a plain file AVPlayerLayer plays directly: no `.movpkg` bundle, no download session or background daemon, no leftover system-managed storage, and we control the size limit (80 MB per video) and eviction. Encrypted or MPEG-TS playlists are not handled (logged and skipped).
- **Cache:** `MotionCache`, in Caches/motion, one file per album and shape. "No motion cover" is remembered too (a small marker that expires after 30 days). Videos are limited to 300 MB total; least recently used are deleted first. A failed album is not retried until the app restarts.
- **Failure:** silent. The still stays; one log line gives the reason (never an address or token).
- **Log lines** (`lock art ...`): `kind=still|tall|square size=<px> cache=hit|miss|none`, then `result=ok bytes=...`, `result=none`, or `result=failed reason=...`.

## Velvet theme (phase 4 part A)
- Code: `Sources/App/Velvet/` (`Velvet.Color`, `Velvet.Font`, `Velvet.Shape`, `velvetCard()`, `velvetRow()`, `VelvetBackground`). Dark only. Fonts Manrope + Newsreader (OFL, licences next to the files), registered with `UIAppFonts`; every custom font uses `relativeTo:` so Dynamic Type works.
- Cover colour: mean of an 8x8 downsample, saturation x1.5 (`CoverColorMath`, unit-tested). Worked out once per cover off the main thread, cached in memory and in `Caches/cover-colours.json` keyed by thumb path. Used for the background wash (35% at the top, gone by a third of the way down), the glowing cover shadow (15% toward white, opacity 0.39, y 12, blur 13) and the accent. Fake-library covers use their placeholder colour.
- iOS 26 chrome is behind `#available`: mini player as `tabViewBottomAccessory`, `tabBarMinimizeBehavior(.onScrollDown)`, `glassEffect` on Now Playing's transport buttons, zoom transition from the mini player's cover. Before iOS 26 the mini player floats above the tab bar on a material. Nothing animates while idle; symbol changes and haptics happen only on taps (one exception, off by default: "Feel the beat", see Cover gestures).

## Listening history (phase 5 part A)
- Plays are counted from events only (play, pause, song end), never a timer. A play counts at 30 s or half the song, whichever is shorter, or when the song ends.
- Counted plays are held in memory and appended in one batch to `history.jsonl` (Application Support, one JSON line per play) when the song changes or the app goes to the background. Plays older than 2 years are folded into `history-archive.json` (totals per song plus the days that had a play, so streaks survive). All disk work runs on an actor, off the main thread.
- Scrobbles and ratings go to Plex at real events only; failures wait in `sync-queue.json` and are sent when the network returns or the app opens. A 4xx answer drops the item; 5xx, 401/403/408/429 or no connection keeps it.
- Stats are computed off the main thread and cached; they are recomputed only when the history changed or the day changed.

## Now Playing (art first)
- A full-screen page over the app (not a system cover), opened from the mini player: it flies up from the mini player's corner (scales and fades in) and closes by pulling it down (past 25% of the height, or a quick flick; else it springs back). No Done button, handle or hint. A drag that starts on the song bar never closes it. VoiceOver: the escape gesture and a hidden "Close" button (`nowPlayingClose`).
- Layout: the cover fills the full width from the top edge and melts into the background over its bottom 30% (moving covers still play). Centred bold title, artist and a small-caps album. Then the progress bar, back / play / next, and one row of small icons: Lyrics, Queue, Visualizer, More. More is a sheet with like, shuffle, repeat, radio, song info, karaoke, the stem mixer and the status pills (quality, shuffle, repeat, Mix).
- Paused, the cover springs to 94%; playing, back to 100%.
- Background (Settings > Covers > Now Playing background): "Cover blur" (default; a heavy blur of the cover, drifting very slowly with one SwiftUI animation, only while the page is shown, a song plays and Low Power Mode is off) or "Black" (pure black, for OLED).
- Song-shape bar: thin bars of the song's loudness (the song map's `energy`, as in Song info), played part filled, drag to seek. Without numbers for the song it is a thin line. It only uses a map already loaded by the Song info sheet for this song; it never makes its own server calls.
- "Lyric line under the song" (Settings > Lyrics, off by default): the current line of timed lyrics in small text, driven by the lyrics page's own position checker (paused when the music is). Nothing shows without timed lyrics.
- Mini player: swipe left for next, right for previous (`MiniSwipe` is the tested rule). Tap still opens Now Playing. No slide with Reduce Motion.
- Pull-down to close is one shared modifier (`PullDownToClose`); the lyrics cover uses it too (only a drag from the top part counts, since the list scrolls). Sheets close with the system swipe.

## Lyrics (phase 5 part B)
- Looked up only when the lyrics page is opened for a song: disk cache, then Plex (a lyrics Stream, `streamType=4`, timed `lrc` first, then `txt`), then lrclib.net if "Find lyrics online" is on. Timed lyrics from any source beat plain text.
- lrclib.net is sent only the artist, title, album and length (and the User-Agent `Gufy/1.0`); never the Plex address, token or any account detail. A 404 means no lyrics. A network failure is not remembered, so the next open tries again.
- Cache: one small JSON file per song in Caches/lyrics (file names are hashes). "None found" is kept 30 days, and is looked up again sooner if the online switch was off when it was written and is on now. Translations are cached per song and language.
- Showing: the current line comes from a binary search on the playback position, run by a `TimelineView` that is paused when the song is paused or the app is not active, and the screen state changes only when the line changes. Nothing runs while the page is closed.
- Translation: only when the Translate toggle is on; all lines in one batch to the phone's language. iOS 26 translates with no screen if the language is installed; otherwise the system `.translationTask` may ask to download it.

## Mixes and weekly recap (phase 5 part C)
- Smart shuffle (`Core/SmartShuffle.swift`): a pure function of the songs, a context (last-played times, liked songs, "now") and a seed, so tests give fixed answers. Songs get a weighted random rank (liked songs 1.6x); songs played in the last 2 days are placed after all the others; a greedy pass then avoids the same artist back to back and the same album within 3 songs, and spreads out an artist who would otherwise end up with songs side by side. "Smart shuffle" (Settings, on by default) off gives the plain random shuffle.
- Play counts per song (`TrackUsage`) are worked out once from the history off the main thread and kept in memory, updated as plays count, so starting a shuffle never waits for the disk.
- Mixes (`Core/Mixes.swift`) are pure functions with hand-checked tests: On repeat (2+ plays in 30 days), Rediscover (3+ plays more than 90 days ago, none since), Deep cuts (rarely played songs of the 5 most played artists, artists taking turns), Liked songs (app like, else Plex rating 10). A mix with fewer than 3 songs is dropped (Liked needs 1). The result is cached in `mixes.json`; `MixSchedule` rebuilds after 24 h (or after 1 h if the last build was empty). A rebuild is only tried when the app opens or Home appears, only while the app is on screen, and not within 4 s of a song start.
- Song radio: `GET /library/metadata/<key>/nearest`. It is asked once per rebuild with the most played song; "Start radio" is only offered when that returned songs.
- Weekly recap: only if `SystemLanguageModel.default.availability` is available (otherwise no card at all). Due when the last one is 7+ days old, runs at background priority, skipped in Low Power Mode. The model only gets a short text summary (week minutes and plays, top 5 artists and songs, streak, busiest hour), and answers with a `@Generable` struct (recap text and one fun name per mix). The result is cached in `recap.json`. `-FakePlex` uses a fixed fake writer so screenshots work.

## Outside the app (phase 5b)
- Siri, Shortcuts and Spotlight use App Intents inside the app itself (no extension). Intents reach the models through `AppServices` (set in `GufyApp.init`); the cached library is loaded synchronously at launch, so an intent that wakes the app in the background finds it. Playback intents are `AudioPlaybackIntent`s and speak only on errors.
- Names are matched with `IntentSearch` (accents, case, punctuation and a leading "The" ignored; exact, then prefix, then word, then contains). Suggestions are the most played (Plex play counts), else the recently added.
- Spotlight: albums, artists and playlists are `IndexedEntity`s. They are re-indexed only when a fingerprint of the ids and names changes, at utility priority, never in Low Power Mode, one job at a time; sign-out removes them. A tapped result runs an `OpenIntent` that sets `AppRouter.pending`; `MainTabView` switches tab and opens the page once the library is ready.
- App Group: AltStore renames groups (adds the team id) and lists them in Info.plist `ALTAppGroups`; `SharedContainer` reads that at runtime. CI ad-hoc signs the app and every extension with the entitlements files in `Config/`, because AltStore copies entitlements from the signature.


## Widgets, Live Activity and controls (phase 5b part B)
- One extension only (`GufyWidgets`): AltStore's free account allows three App IDs, so the app plus this one use 2. CI fails if the IPA has no appex or more than one.
- Data flow: `WidgetSync` (app) sees song changes and play/pause from `PlayerModel.publishNowPlaying`, and mix rebuilds from `MixesModel`. `WidgetSnapshotWriter` (an actor, off the main thread) writes `widget-snapshot.json` and a 300 px cover JPEG into the App Group folder only when the snapshot changed, then calls `WidgetCenter.reloadTimelines` and `reloadControls`. Nothing polls; widget timelines use `.never`.
- Covers are downsampled once per song from the app's own cover cache (or one request); old cover files are deleted.
- Buttons in widgets, the Live Activity and controls are `AudioPlaybackIntent`s in `Sources/Shared`. They run inside the app process; `PlaybackBridge.handler` (set in `GufyApp.init`) does the work. In the extension the handler is nil.
- Live Activity: OFF by default (Settings > Widgets > "Gufy player on lock screen and Dynamic Island", `WidgetSync.liveActivityEnabled`; iOS cannot split lock screen and Dynamic Island), because it sits under the iPhone's own player. Off ends any running or leftover one. Updates are coalesced (`LatestValueCoalescer`: only the newest wish is applied), a song change pushes the new title at once and again when the cover file is ready, and play/pause is a `Toggle(isOn:intent: SetPlayingIntent())` so iOS flips the icon instantly. When on: started when playback starts (needs the app in the foreground, so a failed start from the background is retried when the app opens), updated only on song change, play/pause, seek or like; progress is `ProgressView(timerInterval:)`. Second setting "Close it when paused" (`liveActivityClosesOnPause`, default on): pausing ends the activity with `.after(+60 s)` (iOS removes it, no timer of ours) and resuming starts a fresh one; a failed start from the background logs `live activity start failed` and is retried when the app opens. Ended 15 minutes after pausing, on sign-out, and restarted on a song change before iOS's 8 hour limit.
- Heart in the Live Activity and the big Dynamic Island: `SetLikedIntent`, the same like as in the app; `WidgetSync.likeChanged` updates the picture, also when Plex refuses. The island's edge glow (`keylineTint`) is the cover colour.
- StandBy: when iOS removes the widget's background (and the home screen is not tinted) the small widget becomes `NowPlayingStandByView`: cover and play button on top, title at full width below.
- Control Center also has Next song, Previous song, Like this song and Shuffle my music (the same shuffle as shake to shuffle).
- The widget views live in `Sources/Shared/WidgetViews.swift` so Settings > Widget preview can draw them in the fake library for screenshots.

## Wake-up alarm (phase 5b part C)
- iOS 26+ only (AlarmKit); before that Settings hides it. The system rings the alarm, so Gufy runs nothing on a timer or in the background. Up to 6 alarms, saved in `wake-alarms.json` (Application Support).
- Each alarm: time, repeat days (none = once), what to play (my top mix, a mix, a playlist, or shuffle everything), snooze (9 minutes, a countdown Live Activity drawn by `WakeAlarmActivity` in the widget extension) and "Keep playing after Stop".
- The sound is a 28 s clip of the first song of the choice, cut once when the alarm is saved (again only when the choice changed or the file is missing): from 30 s into the song (10 s for short songs), fading in from 20 % over 4 s and out over the last 1.5 s, written as 16-bit CAF into Library/Sounds. If that fails the standard alarm sound is used. Orphan clips are deleted on launch.
- Stop runs `WakeStopIntent` (an `AudioPlaybackIntent` + `LiveActivityIntent` in `Sources/Shared`, handled in the app through `WakeBridge`), which starts the chosen music when "Keep playing" is on. When the app opens, a one-time alarm that already rang is shown as off, and a repeating one missing from the system is scheduled again.
- `WakeScheduling` hides AlarmKit; the demo (-FakePlex) uses `FakeWakeScheduler` and one sample alarm.

## Gufy server account (phase 6 part A)
- Settings > Gufy server. Username and password; a new account also needs the server's invite code (set on the server, not in the app).
- Two addresses: Home (may be plain http on the local network) and Away (https only, e.g. the Cloudflare tunnel). With both set, Home is tried with a 2 s `/health` check; the pick is kept until the network changes (NetworkWatcher events, no polling).
- Tokens: the access token (about 15 minutes) lives only in memory; the refresh token lives only in the Keychain. Refresh tokens are single-use, so each new one is saved at once and only one refresh runs at a time. A refused refresh signs the user out with a message.
- Listens: each play that counts (the same rule as the Plex scrobble) is queued on disk while signed in (at most 2000, older than 30 days dropped) and sent in batches when the app becomes active or goes to the background, or after signing in. Each listen has a fixed id so a retry never counts twice.
- Logs never hold an address, token, username, song, artist or album.

## Search in Settings (phase 12)
- A magnifying glass in the Settings bar opens a search page (`SettingsSearchView`); tapping a result goes back and scrolls to that setting. A new setting needs an entry in `Sources/Core/SettingsIndex.swift` to be found.

## Cover gestures (phase 12)
- `CoverTouchLayer` is an invisible layer over the Now Playing cover: double-tap likes (never unlikes), hold opens a menu, pinch opens `CoverViewer` (cover only, zoom up to 4x; a 3000 px picture on the first zoom, not in Low Data Mode, never saved).
- `PullDownToClose` is told when a pinch is on (`blocked`, checked on every move) and resets itself when iOS cancels the drag, as it does when the menu opens.
- The invisible Close button lies over the cover, so it takes touches only with VoiceOver or Switch Control on (and in the demo, for the tests).
- Feel the beat (`BeatTaps`): off each time the page opens. Its 30 Hz check exists only while it is on, music plays, the app is in front, not in Low Power Mode and not on AirPlay. At most one tap per 0.25 s.
- About this album (`AlbumFacts`): bottom of the More sheet. The label is fetched from Plex when the card shows and kept in memory.
- Share cards (`ShareCardImage`): drawn at a fixed size whatever the phone's text size, saved as a JPEG in the temporary folder, shared with the system sheet. Lyrics: up to five lines (`LyricPick`), always in song order.

## Equalizer (phase 6 part A)
- Same as the desktop player: 10 peaking bands (31 Hz to 16 kHz, Q 1.4, ±12 dB), preamp (-12 to +12 dB), presets Flat, Bass boost, Treble boost, Vocal, V shape; RBJ cookbook filters.
- Preamp: the part at or below 0 dB still gets automatic headroom (lowered by the height of the EQ boost); any boost above 0 dB is added on top of that. After the filters, a stereo-linked peak limiter (ceiling -1 dBFS, instant attack, 150 ms release; `EQMath.limit`, one Float of state per song, reset in prepare, only runs while the EQ is on) keeps loud parts from crackling. The old soft limiter stays after it as a last backstop.
- AutoEQ: the headphone list (AutoEq's INDEX.md on GitHub) is fetched only when the search page opens and kept 30 days; a picked profile's parametric filters replace the bands until "Back to my EQ".
- Runs as an `MTAudioProcessingTap` in each song's audio mix. Every song gets its tap once, when it is made (see "Smooth transitions"); with the EQ off the tap passes the audio through untouched. The audio thread never allocates, blocks or logs.

## AutoMix (phase 6 part B)
- The Gufy server renders each blend with its copy of the desktop engine, from its own library files; the phone never mixes. It names songs by ContentHash (two XXH64 of the file's bytes, as the desktop), worked out from the cached file only when that file is the Original (Wi-Fi) download, and remembered per song so later plays (even on mobile data) know it.
- Wire format follows the SERVER's engine copy (v5p7 on 2026-12-01), not the desktop's newer one. If the server's engine changes, its refusal names the blend its own way; the phone asks once more under that name and remembers it.
- When: with a next song known, both files on disk and the outgoing song within 150 s of its end (an AVPlayer boundary time, no timer). `earliest` = playhead + 45 s (12 s if under 90 s are left), as on the desktop. Analysis is asked for with priority "now" if a song is not ready at the chosen rate (48000, else 44100). Long waits use the server's 20 s long-polls, never a timer, and stop if the blend could no longer be on time.
- Playing it: the outgoing item gets `forwardPlaybackEndTime` = out_start + 0.25 s; the preloaded next item is replaced by one composition item: the blend (as a float WAV in Caches/blends) then the incoming song from `incomingFrom`. That item IS the next song for the queue, listens and Now Playing; its shown time is item time + `incomingOffset`, never below 0. EQ taps attach as for any item.
- Order of work at a handoff: the blend item is loaded, checked playable and given its audio mix before it is inserted; the outgoing item's end time is set once, right after. The next song is preloaded the same way (mix first, then insert). Heavy file work (inflate, WAV, write) runs off the main thread; Now Playing, cover and preload updates wait 0.8 s after the blend starts. The tap passes audio through unprocessed rather than going silent when something is wrong.
- Dropped (back to the plain gapless change) on: skip, seek past the blend's start, queue or shuffle or repeat change, AutoMix off, a failure, or a blend that is late. Never blended: the same song twice, repeat-one, songs under 8 s, album neighbours (track n to n+1) when "Keep albums gapless" is on.
- Settings > Sound: AutoMix (on), Keep albums gapless (off), Longer blends (off), Use on mobile data (off). Wi-Fi only unless that toggle is on (a blend is 7-20 MB of raw audio); Low Data Mode always blocks. A 403 says the account lacks the analyse right and AutoMix waits until the next sign-in.
- Downloaded Originals are hashed and blended like cached ones; songs downloaded in 320/192 are not (hashing a transcode would give a wrong name).
- Fake mode (`-FakePlex`): off unless `-FakeAutoMix`; then a FakeBlendMaker makes a 4 second tone blend at once so the UI test sees the whole path on the simulator. `-FakeShortSongs` makes the demo album songs 30 to 34 seconds long so the test can wait for a song to end (dragging the simulator slider does not always seek). The "Mix" pill shows only while a blend is lined up.
- Logs say what happened (ask, ready, skipped reason=, dropped reason=, played) and never a hash, name, address or token.

## Smooth transitions (no clicks)
- Every song item gets its audio tap ONCE, before it is queued, and keeps it. A playing item's `audioMix` is never swapped or set to nil (that rebuilds the audio chain and clicks); EQ, Karaoke, stem mixer, edge line and Milk only change numbers the tap already reads. With nothing wanted the tap passes the audio through.
- A tap that starts (prepare) has cold filters, so it starts flat and fades to the EQ settings over `EQMath.rampFrames` (1024 frames, about 23 ms), and fades its sound in from 0 over 20 ms (`SmoothTransition`). A blend item skips the sound fade-in (it carries on from the song before; a dip would be heard) but still ramps its filters.
- The outgoing song's stop time uses a 1/7,056,000 s scale (whole ticks at 44.1 and 48 kHz) so it ends on the blend's first sample; the blend file itself holds the cross-fade, so the outgoing item is not faded separately.
- After a blend, Karaoke's voice part comes in over 0.1 s (`voiceEntryGain`) instead of jumping on.
- Not solved here: AVQueuePlayer's own hand-off between two items has no guaranteed sample-exact join. If a phone still hears a tick at the blend start, the fix is one stitched `AVComposition` of the outgoing tail, the blend and the incoming song, built when the blend arrives.

## Karaoke and Song info (phase 7 part A)
- The server separates each song's voice (`/api/analysis/{hash}/vocals`, a `vocals.gvox` file: zstd blocks of 16-bit second differences, see VoiceFile.swift) and works out a song map (`/map`: tempo, Camelot key, sections, singing stretches, energy per bar). The phone never separates or analyses audio; it only subtracts the server's voice and draws the map.
- Our own zstd decoder (Zstd.swift, plain Swift, like Inflate): Apple's Compression has no zstd before iOS 26.
- Karaoke modes: Normal, Karaoke (song minus voice x (1 - voice level)), Voice only. Session only, not saved. Changes ramp over 4800 frames so nothing clicks.
- Voice download (about 20 MB) on Wi-Fi only (AutoMix's rule), kept in Caches/voices (oldest removed past 300 MB). The current song's voice is decoded whole into raw 16-bit memory (songs over 15 minutes: not offered). A 409 means the server is making it: ask again with growing gaps, only while karaoke is wanted. 404: ask for analysis "now" first. 403: account lacks the analyse right until the next sign-in.
- Line-up: before subtracting, a stretch of the song where the voice sings is read with AVAssetReader (off the audio thread) and matched against the voice within ±48 frames (the desktop's rule: keep the slot that removes most, only if it removes at least 60% of the voice's power). No match: no subtraction, and the sheet says so.
- One audio tap per item: voice stage first, then the EQ. Installed when the EQ is on or karaoke is wanted; with both off, songs get no audio mix (no cost). The tap reads its frame position from MTAudioProcessingTapGetSourceAudio's time range. AutoMix composition items: no subtraction during the blend, then the incoming song's voice from `incomingFrom`. Skipped when the voice's rate differs from the item's.
- Song info sheet (Now Playing, "info.circle"): BPM, key ("A minor · 8A"), energy bars with section marks, singing bands and the playhead (tap to seek), intro end and outro start. The map is small and fetched on any network. Only Original-file songs (the server knows songs by their file's hash).
- Fake mode (`-FakePlex`): Song info shows a fixed made-up map; Karaoke says "On" but leaves the sound alone.
- Part B (later): the 4-part stem mixer (voice, drums, bass, other) from the server's GMB1 masks. Needs an FFT on the phone while playing, so it costs battery; to be weighed first.

## Stem mixer (7B)
- Four sliders (Voice, Drums, Bass, Other) turn parts of the playing song up or down, plus three presets. Sheet opens from the "Mixer" button on Now Playing.
- How: the Gufy server makes a per-bin mask file ahead of time (GMB1). The player tap runs a short-time transform on the song, scales each bin by the mask mix, and transforms back. Order in the tap: voice stage, mixer stage, EQ.
- Hand-off: the model decodes the blocks around the playing spot off the main thread and publishes them as a window through a lock-protected shared pointer (the same style as the karaoke voice data); the tap only try-locks and bypasses if busy. Old blocks are freed only after the new window is in place, so the audio thread never reads freed memory.
- Battery: no timers and no polling. The window moves on a one-shot boundary observer plus seek callbacks. Nothing is fetched while the sliders are flat. Downloads use Wi-Fi only unless "Use on mobile data" is on; Low Data Mode always blocks; cached masks work on any network. The next queued song's masks are fetched once.
- Latency: the transform adds one frame of delay, 2048 frames (about 46 ms at 44.1 kHz; 4096 at 88.2/96 kHz, about 46 ms at 88.2).
- Cache: Caches/masks/<hash>-<rate>.gmb, oldest-used removed above 300 MB.
- Not done: masks with downloaded albums offline, blends (mixer is off while two songs blend), rates other than 44.1/48/88.2/96 kHz.

## Moving covers (phase 11)
- **In the app** (`Sources/App/Motion`): the grid, album header, mini player and Now Playing play a looping, muted video when one exists. At most 6 play at once (`MotionCoverRules.maxPlaying`), the most recently shown first; all pause in the background and in Low Power Mode. Reduce Motion is ignored here on purpose (the user asked for moving covers everywhere); the Settings "Moving covers" switch turns them off.
- **Looping and restart:** `AVPlayerLooper` loops; if iOS pauses a visible cover (audio interruption, media reset, stall, foreground, back in a window) `MotionResume` decides to play again,; a failed looper is rebuilt (max 3 times). Event driven, no timers.
- **Where videos come from, in order:** the user's own animated `cover.webp` files (made into videos by the Gufy server, below), then Apple Music motion covers (`AppleMotion`). Videos are fetched on Wi-Fi only (not expensive, not Low Data) and cached.
- **Lock screen (iOS 26), full screen 3:4:** Apple's tall video, then the user's own tall video, then a video the phone makes itself by slowly panning across the still cover (`TallCoverMaker`, made once per album, cached), so every album fills the screen. Square: own, then Apple. Settings "Fill the lock screen" (`lock.fillScreen`, default on) turns the tall shape off. It only moves with Auto-Play Animated Images on (Settings › Accessibility › Motion) and Low Power Mode / Low Data Mode off; iOS decides, not the app.
- **Own covers via the Gufy server:** the server finds animated `cover.webp` / `folder.webp` / `front.webp` files in the music library, matches them to albums by the audio in that folder, and turns each into `square.mp4` (up to 720 px) and `tall.mp4` (3:4, up to 1080x1440) at low priority every 6 hours. The phone reads `GET /api/covers/motion` (a small list: id, artist, album, which shapes) when signed in to Gufy, at launch and on coming back, at most every 6 hours, and downloads a video only when its cover is about to show. Matched on album artist + album (case, accents and spacing ignored), else album alone when only one cover has that name. The server lists each cover a second time as `*Album`, the user's tag style for unreleased eras, so the era album shares the release's cover (a cover in the era's own folder wins). Server videos keep the source's own frame rate when its frames are steady (1:1, no repeated frames), else 30 fps.
- **Phone-made lock cover ("Breathe"):** `TallCoverPath` gives a pose per frame: zoom 1 + 0.06·e and a sideways lean of 0, -0.2 or +0.2 · e of the free travel, with e = (1 - cos 2πt)/2, so the loop ends where it began. The version (centre, left, right) comes from FNV-1a 64 of the album key mod 3 (never Swift's `hashValue`, which changes per launch). Key frame every 2 s, H.264 High 2.5 Mbit/s. Files are named `r<revision>-<style>-<sha>.mp4`; a new revision deletes the old files first.

## Visualizers (Phase 8)
- The mini player edge line measures its levels on the phone: an 8-band Goertzel meter in the audio tap (final output, even with a flat EQ), published lock-free as one packed word. This replaces the earlier idea of a server-made loudness file for this part. The meter and drawing run only while the line is visible (app in front, music playing, Low Power Mode off); no timers or polling. With no levels (e.g. AirPlay) the line rests flat.
- The mini player edge is a "liquid bar" (8A2): its own layer laid over the whole tab view (an overlay in MainTabView), never part of the mini player, so the iOS 26 glass bar cannot clip it. The mini player reports its on-screen frame (EdgeBarFrame, in window coordinates); the layer draws exactly over the bar's top edge, 36 pt of headroom plus 8 pt of glow room above it and 14 pt of rounded corner below the top edge. The edge spans the bar's full width, with a thin glowing rim and a soft milky fill, and follows the capsule's corners down at both ends. It takes no layout space and has no hit testing, so lists scroll under it. The six looks all ride this edge and add their own texture. Motion (Core, pure): Calm (critically damped spring, leans towards the average), Smooth bounce (default, spring with about 12% overshoot), Punchy (fast attack/release). A slow auto-level (about 4 s memory, x0.55 to x1.5) turns loud songs down, and a soft ceiling bends peaks over above 60% of the headroom so nothing passes 36 pt. Colour: Cover colour (default, fades to the next song's colour over 1.5 s), Milky white, Two-tone (cover colour into a neighbouring hue across the bar). Paused: the edge eases down and the timeline stops. Low Power Mode: 30 frames a second and no soft shadow. The demo (-FakePlex) makes up music levels so screenshots show it moving; `-EdgeVizLook <look>` turns a look on in the demo.
- Full-screen Milk (8B, branch p8b): a port of the desktop's MilkDrop-style feedback engine (secret_player milk.rs, milk_presets.rs, viz_palette.rs, milk.wgsl). Each frame warps, fades and recolours the last frame, then draws the music on top. 70 presets (the desktop has 70, not 72), soft 2.5 s cuts between them in one of six sweep patterns. The contract is Sources/Core/MilkContract.swift.
  - Engine (Sources/Core/MilkEngine.swift, MilkPresets.swift, MilkPalette.swift): plain Swift, unit tested. Presets are Swift functions, as on the desktop. The picture's shape follows the screen (desktop fixed 16:9): presets read `aspect` instead of the desktop's ASPECT.
  - Aspect: the picture texture has the screen's shape (aspect = width / height, about 0.46 on a phone held upright). The warp shader (Milk.metal) reads the real aspect from the uniforms (`milk_aspect`, aspect x over aspect y) for the corner radius, the kaleidoscope fold, the sweep patterns and the vignette, instead of the desktop's fixed 16:9, so circles stay round and rotation does not squash; at 16:9 the numbers are the same as before. Mirrored and tested in Core as `MilkAspect`.
  - Drawing (Sources/App/Visualizer/Milk*.swift, Milk.metal): two rgba16Float targets at the quality size (long side 480 / 640 / 960, Medium by default), a warp pass, three vertex-list draws, then the composite to the screen. Colours only come from the current cover (256-step loop texture).
  - Sound: the audio tap's meter also publishes the three energies and the last 512 samples of each side, only while the picture is on screen. No levels (AirPlay) → the desktop's pretend motion.
  - Battery: runs only while it is on screen and the app is active; 60 fps, 30 fps in Low Power Mode or when the phone is hot; nothing is made until it is first opened.
  - Screen (MilkView.swift, MilkModel.swift, Core/MilkShow.swift): opened with the wave button on Now Playing (full-screen cover). Tap shows the name, close, previous and next; swipe changes the look. A CAMetalLayer driven by a CADisplayLink (not MTKView). Settings → "Full-screen visualizer": Preset (Shuffle or one look), Quality, Change every (seconds). When the cover gives no colours, three shades of the cover's tint are used.

## Downloads (Phase 10)
- Keep an album or playlist on the phone: a round Download button next to Play/Shuffle on the album page, a toolbar button on the playlist page. A "Downloads" card on Home (under the Continue hero; there is no Library tab) opens the Downloads screen: size and progress per group, swipe to delete, Delete all (asks first), the pause reason and the total. Song rows (TrackRow, used on every list) show a downloaded mark by the length and are dimmed when they cannot play offline.
- Core/DownloadStore keeps the list and files in Application Support/Gufy/Downloads (not Caches, so iOS never empties it; excluded from iCloud backup). Core/DownloadPlan holds the rules (order, progress, when to wait).
- App/Downloads/DownloadsModel uses one background URLSession ("gufy.downloads"), one song at a time, so downloads go on while the app is closed. Reuses a song already in the play cache.
- Settings → Downloads: Quality (Original by default, High 320, Smaller 192), "Use mobile data" (off), "Offline mode" (only play what is on the phone). Never downloads in Low Data Mode.
- Playback: a downloaded file plays first (PlayerModel.readyFile), and downloaded songs are never prefetched. In Offline mode or with no network, songs that are neither downloaded nor in the play cache are skipped at once (one pass, so repeat-all cannot loop); if nothing can play, playback stops with "Nothing downloaded to play offline". Turning Offline mode on mid-song lets that song finish.
- Retries without timers: songs that failed are tried again after a network change, a settings change, re-adding the group, or the app coming to the front. NetworkWatcher.addListener lets more than one model hear network changes (the first report counts too).
- Still covers of downloaded groups are saved too (while the app is open), so they show offline; CoverView looks for a saved cover first.
- Moving covers of downloaded ALBUMS are kept too (not playlists): once an album's songs are done, DownloadsModel copies its square and tall videos into Downloads/motion/ (hash file names only, excluded from backup). It takes the video from the cache when it is there, else fetches it (the user's own Gufy server cover first, then Apple, same order as the covers on screen), one at a time, under the downloads network rule (Use mobile data; never Low Data Mode; also needs "Moving covers" on, and tall needs "Fill the lock screen" on). "None found" is remembered for 30 days (a .nomotion note). Kept videos are never evicted; removing the album deletes them, Delete all empties the folder, and "Downloaded music" in Settings counts them. The covers on screen and the lock screen look in this folder first, so they move with no network. The phone-made "Breathe" lock cover can be made offline: the lock screen's still comes from the downloaded cover when there is no network copy. Rules and file names: Core/DownloadMotionPlan.swift.
