# TODO

Every phase ends with a working IPA on the phone. Full plan and reasons: `DESIGN.md`.

## For Zima
**Phase 3, step 1: playback engine.** Read DESIGN.md first, especially "Performance and battery" (a standing rule for every change). Port the playback URLs from `secret_player/src/plex.rs` (`stream_url`, `transcode_url`; find by name).
- `Sources/Core`: a pure queue model (play list from index, next, previous, shuffle that keeps the current song, repeat off/all/one, move/remove, history) with unit tests; a song file cache (download a whole song to Caches in one burst, keep the current + next 2, size limit with oldest-first eviction) with tests through the URLProtocol stub.
- `Sources/App`: one player built on AVQueuePlayer that plays from the cached file when it is ready, else streams; preloads the next song; lock screen and Control Center (play/pause/next/previous/seek, cover, title, artist, album; Now Playing info set on change only); pauses for calls/Siri and when headphones are unplugged, resumes after an interruption only when iOS says it should.
- Quality: Original on Wi-Fi; a transcode on mobile data and in Low Data Mode (setting in Settings: Automatic / Original / Smaller). Use NWPathMonitor to switch quality and re-pick the server address (home vs internet) when the network changes.
- UI: tap a song in an album, artist, playlist or search to play from there; a mini player above the tab bar; a Now Playing screen (cover, title, progress bar with seek, play/pause/next/previous, shuffle, repeat) and a queue view. Progress updates only while visible.
- Fake mode: `-FakePlex` plays a short built-in tone file per song so UI tests can play, skip and screenshot the mini player, Now Playing and queue.
- Performance tests (see DESIGN.md "Measure"), with a 20,000-song fake library.
- Check: CI green, screenshots of the new screens, TODO updated. The user then tests on the phone: lock screen, calls, headphones, mobile data, and a gapless album.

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
- AVQueuePlayer queue: shuffle, repeat, seek, a queue view, Now Playing, mini player.
- Lock screen and Control Center. Pause for calls and when headphones are unplugged.
- Fetch the next song ahead of time. Quality setting: Original, or a transcode on mobile data.
- Gapless album test. If gaps are audible, switch to AVAudioEngine.

## Phase 4: downloads
- Download albums and playlists in the background. A Downloads screen with sizes and delete. Offline mode.

## Phase 5: animated covers everywhere
- Port `secret_player/src/apple_motion.rs`, with a per-album cache (including "none found").
- A looping, muted `MotionCover` view in the grid, album, artist, Home, mini player and Now Playing.
- Only on-screen covers play, at most about 6. Pause in the background and in Low Power Mode. Save covers offline for downloaded albums.

## Later
- Gufy account: listens, crash reports, device handoff.
- Custom alternate covers from the PC.
- EQ, AutoMix, lyrics. CarPlay needs the paid Apple account.
