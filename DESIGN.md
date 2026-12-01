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
- **Gufy server** (`api.gufy.xyz`): not used in v1. It's for later: listens (`/api/stats/listen`), crash reports (`/api/crashes`) and device handoff.

## Code layout
- `Sources/Core`: pure logic (Plex client, library cache, queue, motion-cover finder, log). Unit-tested.
- `Sources/App`: SwiftUI screens, the audio engine, lock-screen controls.
- `Tests/`, `UITests/`: UI tests attach a screenshot of each screen. That's how the screens are checked without a Mac.

## Decisions
- **No Rust in the app.** The desktop code relies on iced, rodio and Windows APIs. Porting the small amount of logic to Swift is simpler than cross-compiling.
- **Playback engine:** AVQueuePlayer. The next song is fetched into a cache ahead of time. Switch to AVAudioEngine only if a gapless album shows audible gaps.
- **Downloads:** background URLSession, which keeps going when the app is closed. Covers are downloaded with AVAssetDownloadURLSession.
- **Animated covers:** only covers that are on screen play, at most about 6 at once. All of them pause in the background and in Low Power Mode. The lock screen stays a still picture, because iOS doesn't let apps animate it.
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
