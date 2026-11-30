# TODO

Every phase ends with a working IPA on the phone. Full plan and reasons: `DESIGN.md`.

## Phase 0: accounts and tools (the user)
- [x] GitHub account. On the PC, install GitHub CLI (`winget install GitHub.cli`), then run `gh auth login`.
- [x] Set the git name for commits: `git config --global user.name "<name>"` (and an email, or GitHub's no-reply address).
- [x] iTunes and iCloud for Windows from apple.com (not the Microsoft Store versions), then AltServer.
- [x] AltStore on the iPhone, installed through AltServer. Turn on Developer Mode in Settings → Privacy & Security.
- [x] Plex: Settings → Remote Access is on, so the phone can reach it away from home.

## Phase 1: pipeline proof (PC)
- [x] `project.yml`, a test-tone app with lock-screen controls, a log with a Share button, and CI (`.github/workflows/build.yml`). Files written; not yet built.
- [x] Public repo `gufy-ios` pushed; CI green on `macos-15-intel` (arm64 Macs never picked the job up). Screenshots checked.
- [ ] Install `GufyPlayer.ipa` from Release `latest` with AltStore. The tone must keep playing on the lock screen, and the lock-screen play/pause must work.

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
