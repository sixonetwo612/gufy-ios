# Gufy (iPhone app)

A native iPhone music player. Phase 1 is a "pipeline proof": a tiny app that
plays a looping test tone, keeps playing on the lock screen and has
lock-screen play/pause controls. It proves the whole route works before real
features are added.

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
