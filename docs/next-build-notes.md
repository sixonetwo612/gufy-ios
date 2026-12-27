Autopilot build (branch autopilot/2026-12-27, not merged into skins or main).

- GufyPlayer.ipa: build BUILD, commit e9a7812, CI run 52176119012. RESULT

New in this build, please check:
- Every look: a sparkles button on Home (a menu row on Pocket) opens Made for you, with all your mixes and Release radar on one page.
- Smart playlists: "Recently played" and "Not played lately" now also count plays made in other Plex apps, once the library has been read again.

Still to check from build 938:
- Add a playlist by describing it ("90s rock, about 1.5 hours"): the rules it understood are shown and can be edited.
- Smart playlists with rules, and playlist folders.
- Home, Made for you: Daily mix (new every day) and Discover (songs you never played, new every week).
- Home: Release radar, new releases by artists you play. The first look can take a while; the music database it asks is often busy.
- Song info: tap for samples, covers and fuller credits.
- Artist page: music videos (open in YouTube).
- Now Playing: the lyric line under the song lights up word by word when the lyrics have word times.
- Looks: album shelf button on every Home, Cover of the day on Contact, a tick ring round Pocket's wheel.
- Listen along: follows the host's speed, and stays paused when you paused it yourself.
- Karaoke and the stem mixer at 0.8x and 1.25x speed: voice and music stay together.
- Settings, Friends: adding a name that does not exist now keeps saying so.

Still to check from build 914:
- Leave a screen with a moving cover, a few times: no crash.
- Halo Home: "Play" button for the era. Pocket Home: "Shuffle songs". Contact Now Playing: the small frames are easier to tap.
- Shake to skip while Now Playing is open: the Undo banner shows at the top.
- Press and hold a song: Suggest less or Never suggest. Settings has the Held back list.
- Lyrics in Japanese, Korean, Chinese, Russian or Greek: how they sound under each line.
- Restore a settings backup: pinned items come back without a restart.

Still to check from the gaps build:
- Play a song that is not downloaded yet, wait until it has finished downloading, then jump around in it: the old spot plays on for a moment, then the new spot, with no silence.
- With AutoMix on, jump in such a song, then let it run to its end: the blend into the next song still comes.
- Move a mixer slider or switch Stage on or off in the middle of a song, then listen to the change to the next song: no skip, echo or gap.

Before this: build 938 (commit a40bdf1, CI run 52136468695).
