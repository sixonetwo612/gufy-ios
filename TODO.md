# TODO

Every phase ends with a working IPA on the phone. Full plan and reasons: `DESIGN.md`.

## For Zima
**Task: phase 2, Plex sign-in + library.** Work in `~/projects/gufy_ios`. Read `DESIGN.md` first.

Goal: the app signs in to Plex, picks the user's server and shows their music library. No playback yet (that is phase 3).

Port the logic from the desktop player's Rust Plex client, `~/projects/secret_player/src/plex.rs`:
- PIN sign-in: `start_pin` (:236), `poll_pin` (:258). The app shows the code, opens plex.tv/link, polls until signed in, and keeps the token in the Keychain (never in files or logs).
- Pick a server: `servers_with_machines` (:285), `listed_server` (:337). Try local then remote connections; remember the choice.
- Library: `music_sections` (:396), `tracks` (:414, paged 200 at a time), `parse_track` (:485), `playlists` (:443). Group tracks into albums and artists.
- Covers: `thumbnail` / `large_cover` (:581-640), through Plex's photo transcoder, with an image cache.
- Cache the library as JSON in Application Support so the app opens instantly, then refresh in the background.

Screens (SwiftUI, `Sources/App`): sign-in screen, then tabs Home / Albums / Artists / Playlists / Search, plus album and artist pages listing tracks. Keep the phase 1 test-tone code reachable from a small Settings or debug screen, and keep the Share log button there.

Logic goes in `Sources/Core` with unit tests in `Tests/`: parsing (use scrubbed sample Plex replies as fixtures, no real tokens, server ids, names or addresses), paging, grouping, search. Network calls go through a `URLProtocol` stub in tests.

UI tests: add a launch argument (e.g. `-FakePlex`) that loads a built-in fake library, so the UI tests can screenshot every screen without a real server. Screenshot each tab plus an album page.

How to check: there is no Mac here. The check is the GitHub Actions run (`.github/workflows/build.yml`, runner `macos-15-intel`, about 20 min). Commit, then push to the `github` remote (public repo `sixonetwo612/gufy-ios`) and also to `origin` (Zima's shared copy, so the PC can pull it). Then `gh run watch -R sixonetwo612/gufy-ios --exit-status`, fix failures, download the `screenshots` artifact (`gh run download <id> -R sixonetwo612/gufy-ios -n screenshots`) and look at every screen. `gh` is in `~/.local/bin`; if it isn't logged in, stop and ask the user to run `gh auth login` and `gh auth setup-git`. The repo is public: gitleaks must pass, and never commit tokens, emails, server names or IPs.

Done when: CI is green, the screenshots show each screen filled with the fake library, and TODO.md marks phase 2 code done (the phone test against the real Plex is the user's).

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
- PIN sign-in, pick a server, load the library (ported from `secret_player/src/plex.rs`), and cache it as JSON on the phone.
- Tabs: Home / Albums / Artists / Playlists / Search. Covers come through Plex's photo transcoder.
- Check that streaming works on mobile data away from home (Plex Pass may be needed for remote playback).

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
