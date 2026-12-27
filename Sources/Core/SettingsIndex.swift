import Foundation

// One searchable setting. `id` is also the scroll id of its row in the Settings list.
struct SettingsEntry: Equatable, Identifiable {
    let id: String
    let title: String
    let section: String
    // Plain-English words people might type, e.g. "battery" for the visualizer quality.
    let words: String
}

// The list of every setting plus the search over it. Pure: no screens, easy to test.
// Keep it in the same order as the Settings screen, and add a line when a setting is added.
enum SettingsIndex {
    static let all: [SettingsEntry] = [
        // Plex
        SettingsEntry(id: "plex.server", title: "Server", section: "Plex", words: "connection address plex"),
        SettingsEntry(id: "plex.songs", title: "Songs", section: "Plex", words: "count library size"),
        SettingsEntry(id: "plex.refresh", title: "Refresh library", section: "Plex", words: "reload update sync rescan"),
        SettingsEntry(id: "plex.signout", title: "Sign out", section: "Plex", words: "log out logout account leave"),
        // Playback
        SettingsEntry(id: "playback.quality", title: "Streaming quality", section: "Playback", words: "stream bitrate data wifi low data"),
        SettingsEntry(id: "playback.gapless", title: "Gapless playback", section: "Playback", words: "gap gapless next song seamless"),
        SettingsEntry(id: "playback.skipSilence", title: "Skip silence between songs", section: "Playback", words: "silence gap quiet trim end start"),
        SettingsEntry(id: "playback.crossfade", title: "Crossfade", section: "Playback", words: "fade blend overlap transition mix seconds"),
        SettingsEntry(id: "playback.speed", title: "Speed", section: "Playback", words: "slowed sped up nightcore tempo faster slower rate"),
        SettingsEntry(id: "playback.keepPitch", title: "Keep pitch", section: "Playback", words: "pitch tempo speed chipmunk time stretch"),
        SettingsEntry(id: "playback.songsAhead", title: "Songs kept ready", section: "Playback", words: "download ahead cache buffer preload storage songs"),
        SettingsEntry(id: "playback.evenVolume", title: "Even volume", section: "Playback", words: "loudness normalize normalise replaygain same level quiet loud"),
        SettingsEntry(id: "playback.autoplay", title: "Autoplay", section: "Playback", words: "autoplay keep playing queue ends radio continue next song"),
        SettingsEntry(id: "playback.heldBack", title: "Held back", section: "Playback", words: "suggest less never suggest again hidden songs autoplay radio block"),
        // Downloads
        SettingsEntry(id: "downloads.quality", title: "Download quality", section: "Downloads", words: "bitrate size offline"),
        SettingsEntry(id: "downloads.mobileData", title: "Use mobile data", section: "Downloads", words: "cellular 4g 5g wifi"),
        SettingsEntry(id: "downloads.mobileQuality", title: "Download quality on mobile data", section: "Downloads", words: "cellular 4g 5g bitrate smaller size"),
        SettingsEntry(id: "downloads.offline", title: "Offline mode", section: "Downloads", words: "airplane no internet only downloaded"),
        SettingsEntry(id: "downloads.keepMasks", title: "Keep stem mixer data", section: "Downloads", words: "stems mixer masks voice drums bass offline"),
        SettingsEntry(id: "downloads.autoFavourites", title: "Download liked songs", section: "Downloads", words: "favourites favorites hearts auto offline"),
        SettingsEntry(id: "downloads.keepRecent", title: "Keep recent songs offline", section: "Downloads", words: "recently played auto offline history"),
        SettingsEntry(id: "downloads.music", title: "Downloaded music", section: "Downloads", words: "storage space delete saved offline"),
        SettingsEntry(id: "downloads.storage", title: "Storage", section: "Downloads", words: "space cache clear free delete size covers lyrics full"),
        // Covers
        SettingsEntry(id: "covers.moving", title: "Moving covers", section: "Covers", words: "animated apple music video"),
        SettingsEntry(id: "covers.fillLock", title: "Fill the lock screen", section: "Covers", words: "wallpaper full cover artwork"),
        SettingsEntry(id: "covers.background", title: "Now Playing background", section: "Covers", words: "blur black oled dark"),
        SettingsEntry(id: "covers.altSeconds", title: "Alternate covers", section: "Covers", words: "pictures photos slideshow album art change turns"),
        // Artists and trackers (Batch 9a)
        SettingsEntry(id: "trackers.open", title: "Trackers", section: "Artists and trackers", words: "leaks sheet google eras unreleased news tracker"),
        SettingsEntry(id: "trackers.gifs", title: "Moving tracker tiles", section: "Artists and trackers", words: "gif glow animated sheet"),
        SettingsEntry(id: "artists.fire", title: "Fire on hot songs", section: "Artists and trackers", words: "flame popular trending top most played"),
        SettingsEntry(id: "artists.fans", title: "Fan counts", section: "Artists and trackers", words: "deezer followers listeners underground mainstream"),
        SettingsEntry(id: "artists.alsoLike", title: "Fans also like", section: "Artists and trackers", words: "similar related artists deezer"),
        SettingsEntry(id: "artists.releaseRadar", title: "Release radar", section: "Artists and trackers", words: "new upcoming albums singles releases musicbrainz"),
        // Import, headphones and sleep (Batch 9b)
        SettingsEntry(id: "import.playlist", title: "Import a playlist", section: "Import", words: "spotify apple music youtube m3u csv exportify transfer move playlist"),
        SettingsEntry(id: "import.history", title: "Import listening history", section: "Import", words: "spotify last.fm lastfm listenbrainz scrobbles plays stats history takeout"),
        SettingsEntry(id: "sound.crossfeed", title: "Crossfeed", section: "Headphones and sleep", words: "headphones stereo speakers bs2b blend sides fatigue"),
        SettingsEntry(id: "sound.crossfeedStrength", title: "Crossfeed strength", section: "Headphones and sleep", words: "headphones light normal strong amount"),
        SettingsEntry(id: "sound.crossfeedHeadphones", title: "Only on headphones", section: "Headphones and sleep", words: "crossfeed bluetooth airpods wired"),
        SettingsEntry(id: "sleep.soundbed", title: "Sleep soundbed", section: "Headphones and sleep", words: "sleep timer rain noise white brown fade bedtime"),
        SettingsEntry(id: "sleep.soundbedKind", title: "Soundbed sound", section: "Headphones and sleep", words: "rain soft noise brown sleep"),
        SettingsEntry(id: "sleep.soundbedMinutes", title: "Soundbed length", section: "Headphones and sleep", words: "minutes sleep rain noise long"),
        // Daily and share (Batch 9d)
        SettingsEntry(id: "daily.rediscovery", title: "Daily rediscovery", section: "Daily and share", words: "forgotten old song day home share card"),
        SettingsEntry(id: "daily.weatherMixes", title: "Weather and time mixes", section: "Daily and share", words: "rain sunny morning evening night mood mix home"),
        SettingsEntry(id: "daily.weather", title: "Weather", section: "Daily and share", words: "location city place open-meteo forecast"),
        SettingsEntry(id: "daily.moments", title: "Moments on Home", section: "Daily and share", words: "save clip 15 seconds reel video share"),
        // Play and make (Batch 9e)
        SettingsEntry(id: "play.beatPads", title: "Beat pads", section: "Play and make", words: "loop jump beat bar drop vocals dj pads"),
        SettingsEntry(id: "play.singRecord", title: "Sing and record", section: "Play and make", words: "karaoke microphone mic voice take record cover"),
        SettingsEntry(id: "play.albumStory", title: "Album story mode", section: "Play and make", words: "story era card facts album listen"),
        SettingsEntry(id: "play.storySeconds", title: "Story card time", section: "Play and make", words: "seconds card long story"),
        SettingsEntry(id: "play.stepTempo", title: "Step tempo", section: "Play and make", words: "running walking run walk steps cadence bpm pace motion fitness"),
        SettingsEntry(id: "play.stepHalfTime", title: "Count half-speed songs", section: "Play and make", words: "half time double steps bpm"),
        // Friends (Batch 9c)
        SettingsEntry(id: "friends.list", title: "Friends", section: "Friends", words: "follow add username people social"),
        SettingsEntry(id: "friends.share", title: "Share what I'm playing", section: "Friends", words: "now playing presence activity private privacy"),
        SettingsEntry(id: "friends.shelf", title: "Friends on Home", section: "Friends", words: "now playing shelf home"),
        SettingsEntry(id: "friends.blends", title: "Blends on Home", section: "Friends", words: "blend mix together weekly taste match"),
        SettingsEntry(id: "friends.beatReactions", title: "Reactions on the beat", section: "Friends", words: "listen along emoji react beat sync together"),
        // Looks
        SettingsEntry(id: "looks.open", title: "Looks", section: "Looks", words: "theme colour color dark black oled font text flat plain icon app icon tint cover sideways landscape rotate turn saver battery pure black shuffle skin era"),
        SettingsEntry(id: "looks.art", title: "Your art", section: "Looks", words: "banner logo era server"),
        SettingsEntry(id: "looks.artCellular", title: "Use cellular for art", section: "Looks", words: "videos wifi banner"),
        // Shuffle
        SettingsEntry(id: "shuffle.smart", title: "Smart shuffle", section: "Shuffle", words: "random order repeat artist"),
        // Siri and Shortcuts
        SettingsEntry(id: "siri.shortcuts", title: "Shortcuts", section: "Siri and Shortcuts", words: "siri voice command"),
        // Widgets
        SettingsEntry(id: "widgets.liveActivity", title: "Gufy player on lock screen and Dynamic Island", section: "Widgets", words: "live activity island"),
        SettingsEntry(id: "widgets.pause", title: "Close it when paused", section: "Widgets", words: "live activity island lock screen"),
        SettingsEntry(id: "widgets.islandSleep", title: "Sleep timer in the island", section: "Widgets", words: "dynamic island countdown sleep"),
        SettingsEntry(id: "widgets.islandUpNext", title: "Up next in the island", section: "Widgets", words: "dynamic island next song queue"),
        SettingsEntry(id: "widgets.islandLyric", title: "Lyric line in the island", section: "Widgets", words: "dynamic island lyrics words"),
        SettingsEntry(id: "widgets.lockLyrics", title: "Lyrics on the lock screen", section: "Widgets", words: "lock screen lyrics words banner"),
        SettingsEntry(id: "widgets.preview", title: "Widget preview", section: "Widgets", words: "home screen standby control center"),
        // Now Playing
        SettingsEntry(id: "np.coverPulse", title: "Cover pulses on the beat", section: "Now Playing", words: "beat bounce pulse cover animation"),
        SettingsEntry(id: "np.upNextStrip", title: "Up next strip", section: "Now Playing", words: "queue next songs strip"),
        SettingsEntry(id: "np.controlHaptics", title: "Haptics on buttons", section: "Now Playing", words: "vibration vibrate tap feel buttons"),
        SettingsEntry(id: "np.headGestures", title: "Nod to like, shake to skip", section: "Now Playing", words: "airpods head nod shake like skip gesture motion"),
        // Lyrics
        SettingsEntry(id: "lyrics.online", title: "Find lyrics online", section: "Lyrics", words: "words songs lrclib internet"),
        SettingsEntry(id: "lyrics.line", title: "Lyric line under the song", section: "Lyrics", words: "words now playing karaoke"),
        SettingsEntry(id: "lyrics.size", title: "Lyric text size", section: "Lyrics", words: "words bigger smaller large huge font size"),
        SettingsEntry(id: "lyrics.font", title: "Lyric font", section: "Lyrics", words: "words serif sans rounded typeface"),
        SettingsEntry(id: "lyrics.wordHighlight", title: "Word highlight", section: "Lyrics", words: "words karaoke sing along word by word timed estimate"),
        SettingsEntry(id: "lyrics.sounds", title: "Show how it sounds", section: "Lyrics", words: "words romaji pinyin romanize latin letters japanese korean chinese russian greek pronunciation"),
        SettingsEntry(id: "lyrics.align", title: "Lyric alignment", section: "Lyrics", words: "words centre center left align"),
        // Test tone
        SettingsEntry(id: "tone.play", title: "Play test tone", section: "Test tone", words: "sound check beep speaker"),
        // About
        SettingsEntry(id: "about.version", title: "Version", section: "About", words: "build number update"),
        SettingsEntry(id: "about.log", title: "Share log", section: "About", words: "debug problem bug support send"),
        // Alarm
        SettingsEntry(id: "alarm.wake", title: "Wake-up alarm", section: "Alarm", words: "clock morning wake time"),
        // Sound
        SettingsEntry(id: "sound.equalizer", title: "Equalizer", section: "Sound", words: "eq bass treble headphones tone"),
        SettingsEntry(id: "sound.automix", title: "AutoMix", section: "Sound", words: "blend crossfade transition dj"),
        SettingsEntry(id: "sound.gapless", title: "Keep albums gapless", section: "Sound", words: "automix no gap pause between songs"),
        SettingsEntry(id: "sound.style", title: "Style", section: "Sound", words: "automix smooth dj natural quick long mode blend"),
        SettingsEntry(id: "sound.long", title: "Longer blends", section: "Sound", words: "automix crossfade length"),
        SettingsEntry(id: "sound.mobileData", title: "Use on mobile data", section: "Sound", words: "automix cellular 4g 5g wifi"),
        // Mini player edge
        SettingsEntry(id: "edge.look", title: "Look", section: "Mini player edge", words: "glow line style off"),
        SettingsEntry(id: "edge.strength", title: "Strength", section: "Mini player edge", words: "glow line brightness intensity"),
        SettingsEntry(id: "edge.motion", title: "Motion", section: "Mini player edge", words: "glow line movement animation"),
        SettingsEntry(id: "edge.colour", title: "Colour", section: "Mini player edge", words: "color glow line cover"),
        SettingsEntry(id: "edge.neon", title: "Neon colour", section: "Mini player edge", words: "color glow line pick"),
        SettingsEntry(id: "edge.height", title: "Height", section: "Mini player edge", words: "glow line size tall"),
        SettingsEntry(id: "edge.barLook", title: "Bar look", section: "Mini player edge", words: "glow line bars shape"),
        SettingsEntry(id: "edge.beat", title: "Bounce on every beat", section: "Mini player edge", words: "glow line rhythm"),
        SettingsEntry(id: "edge.kick", title: "Glow on every kick", section: "Mini player edge", words: "glow line bass drum"),
        SettingsEntry(id: "edge.sparks", title: "Sparks on big moments", section: "Mini player edge", words: "glow line fireworks"),
        SettingsEntry(id: "edge.voice", title: "Singing line", section: "Mini player edge", words: "glow line vocals voice"),
        // Full-screen visualizer
        SettingsEntry(id: "viz.preset", title: "Preset", section: "Full-screen visualizer", words: "milkdrop look pattern shuffle favourites favorite star"),
        SettingsEntry(id: "viz.quality", title: "Quality", section: "Full-screen visualizer", words: "battery power smooth sharp milkdrop"),
        SettingsEntry(id: "viz.changeEvery", title: "Change every", section: "Full-screen visualizer", words: "seconds timer shuffle milkdrop"),
        // Screensaver
        SettingsEntry(id: "screensaver.on", title: "Show screensaver", section: "Screensaver", words: "screensaver idle awake lock visualizer"),
        SettingsEntry(id: "screensaver.charging", title: "Only while charging", section: "Screensaver", words: "screensaver battery plugged power"),
        SettingsEntry(id: "screensaver.after", title: "Start after", section: "Screensaver", words: "screensaver minutes idle wait"),
        SettingsEntry(id: "tv.visualizer", title: "Visualizer on TV", section: "Screensaver", words: "airplay hdmi external screen mirror television"),
        SettingsEntry(id: "viz.changeOnDrop", title: "Change look on the drop", section: "Full-screen visualizer", words: "beat song map milkdrop shuffle switch"),
        // Your server
        SettingsEntry(id: "server.gufy", title: "Gufy server", section: "Your server", words: "account sign in history automix"),
        SettingsEntry(id: "server.backup", title: "Back up settings", section: "Your server", words: "backup restore copy save new phone"),
    ]

    // Lower-case, no accents, split into words.
    static func words(_ text: String) -> [String] {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return plain.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
    }

    // True when every typed word starts some word of `target`.
    private static func matches(_ typed: [String], in target: [String]) -> Bool {
        return typed.allSatisfy { word in target.contains(where: { $0.hasPrefix(word) }) }
    }

    // Entries for the typed text. Title matches come first, then the rest, each in list order.
    // A blank search gives the whole list.
    static func search(_ text: String) -> [SettingsEntry] {
        let typed = words(text)
        if typed.isEmpty { return all }
        var inTitle: [SettingsEntry] = []
        var elsewhere: [SettingsEntry] = []
        for entry in all {
            let titleWords = words(entry.title)
            if matches(typed, in: titleWords) {
                inTitle.append(entry)
            } else if matches(typed, in: titleWords + words(entry.section) + words(entry.words)) {
                elsewhere.append(entry)
            }
        }
        return inTitle + elsewhere
    }
}
