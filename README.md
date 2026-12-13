# Gufy (iPhone app)

A native iPhone music player for your Plex server. It is built without a Mac:
GitHub builds and tests it, and you install it with AltStore.

## Features

- Sign in with Plex and play your whole library, at home or away
- Gapless playback, a smart queue, shuffle that avoids repeats and sleep timer
- AutoMix: smooth blends between songs, made by the Gufy server
- Equalizer with headphone profiles
- Synced lyrics, translation and word-by-word highlighting
- Karaoke mode and a stem mixer (voice, drums, bass and more)
- Downloads for offline listening
- Moving album covers, also full screen on the lock screen
- Full-screen Milk visualizer and a glowing edge line on the mini player
- Stats, year in review and mixes made from what you listen to
- Siri, Shortcuts, widgets, Dynamic Island, Control Center and a wake-up alarm
- Themes, fonts and alternate app icons
- Party queue and listening with friends
- Import playlists and listening history from other services

## Roadmap

`██████████████████░░` 91% (162 of 179 items built)

Coming next:

- Hum to find a song
- Stem mixer offline and during AutoMix blends
- Upload songs the server does not have yet
- A song-shape progress bar for every song
- Apple Watch app and CarPlay (need the paid Apple developer account)

See the full list in [ROADMAP.md](ROADMAP.md).

## How it is built

There is no Mac. Every push to `main` runs GitHub Actions on a macOS machine
that generates the Xcode project (XcodeGen), runs the tests, takes screenshots
and produces an unsigned `GufyPlayer.ipa`. The IPA is attached to the
`latest` release (and to the run as an artifact). The screenshots are an
artifact called `screenshots`.

## Install on the iPhone (AltStore)

1. On Windows, install iTunes and iCloud from apple.com (not the Microsoft
   Store versions), then install AltServer from altstore.io.
2. On the iPhone, turn on Developer Mode (Settings > Privacy & Security >
   Developer Mode) and restart when asked.
3. Install AltStore on the phone through AltServer (phone plugged in or on the
   same Wi-Fi).
4. Download `GufyPlayer.ipa` from the `latest` release on the phone, then open
   it with AltStore (Share > AltStore) to install it. AltStore signs it with
   your free Apple ID.

Free Apple ID limits:
- The app must be refreshed every 7 days. AltStore does this over Wi-Fi while
  AltServer is running on the PC.
- A free account can have at most 3 sideloaded apps at once.
