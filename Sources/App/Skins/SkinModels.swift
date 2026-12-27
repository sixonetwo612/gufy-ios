import SwiftUI

// Looks as themes: the three shared screen models every skin draws from (DESIGN.md "Looks as themes").
// A skin is views only: it reads one of these models and calls its actions. It never touches
// PlayerModel, the library or ArtStore's state itself, which is what makes a swap instant and safe.
// The models are built from the app's real state by SkinModelFactory.swift (WithNowPlayingModel etc.).
//
// Rules that must always hold:
// - Every field a skin needs is here; a skin that wants more gets a new field here, not a back door.
// - `era.art` is nil when the album has no art OR "Your art" is off; skins then draw the fallbacks
//   (SkinEraArt.source(_:)), never an empty or broken view.
// - Actions are plain closures; calling one from any skin does exactly what the classic screen does.

/// One era's art as a skin sees it.
struct SkinEraArt: Equatable {
    /// The era's title (ArtEra.title), else the album title. Used for "Look follows the era".
    var title: String
    var albumTitle: String
    var artist: String
    /// The album's art; nil when it has none or "Your art" is off.
    var art: ArtAlbum?
    /// The library's still cover (CoverView `thumb`).
    var thumb: String?
    /// The cover's main colour when known (CoverColor), for tints and veils.
    var tint: RGBColor?

    var available: EraArtAvailability { EraArtAvailability(art) }

    /// What a slot really draws after the fallbacks (SkinArtFallback).
    func source(_ slot: SkinArtSlot) -> SkinArtSource { SkinArtFallback.source(for: slot, in: available) }

    /// The asset behind a source; nil for .blurredCover, .titleText and .stillCover (drawn from `thumb`/`albumTitle`).
    /// The logo gives the still when there is one, else the motion logo (ArtLogoView picks motion itself when allowed).
    func asset(for source: SkinArtSource) -> ArtAsset? {
        switch source {
        case .scene: return art?.banner?.scene
        case .figure: return art?.banner?.art
        case .logo: return art?.logo?.still ?? art?.logo?.motion
        case .pendant: return art?.pendant
        case .movingCover: return art?.covers.first
        case .blurredCover, .titleText, .stillCover: return nil
        }
    }

    /// The tint as a SwiftUI colour, or `fallback` when unknown.
    func tintColor(or fallback: Color) -> Color {
        guard let t = tint else { return fallback }
        return Color(red: t.r, green: t.g, blue: t.b)
    }
}

/// One song as a skin sees it.
struct SkinSong: Equatable, Identifiable {
    /// Track.key.
    var id: String
    /// The title without its version mark (SkinText.splitVersion).
    var title: String
    /// "V2" for "Psycho CEO [V2]", else nil.
    var version: String?
    /// The line under the title: "prod. …" when producers are known, else the song's artist.
    var credit: String
    var artist: String
    var album: String
    var duration: Double
    var number: Int?
    var bpm: Double?
    /// "FLAC 16-bit 44.1 kHz" style quality label (PlayerModel's Track.qualityLabel), nil when unknown.
    var quality: String?
    var year: Int?
    var thumb: String?
}

/// What every button on every skin does.
struct SkinActions {
    var playPause: () -> Void = {}
    var next: () -> Void = {}
    var previous: () -> Void = {}
    var seek: (Double) -> Void = { _ in }
    var toggleLike: () -> Void = {}
    /// Close Now Playing (the down chevron / pull down).
    var close: () -> Void = {}
    /// Open the quick-swap screen (hold the Now Playing background).
    var openSwap: () -> Void = {}
    /// Open the queue (tap the next-song peek; there is no queue button on Now Playing).
    var openQueue: () -> Void = {}
    /// Open the "…" sheet (today's More sheet).
    var openMore: () -> Void = {}
    /// Close Now Playing and open an album's page (Album.id), e.g. a neighbouring era's ribbon.
    var openAlbum: (String) -> Void = { _ in }

    static let none = SkinActions()
}

/// Now Playing.
struct NowPlayingScreenModel {
    /// nil when nothing plays: skins draw the era art with an empty song area.
    var song: SkinSong?
    var era: SkinEraArt
    var isPlaying: Bool
    var isLiked: Bool
    /// Song-shape energies 0...1 (SongShape.levels), nil = unknown (draw a flat line).
    var levels: [Double]?
    /// Seconds played. Not published: read it inside SkinProgressReader (a TimelineView).
    var elapsed: () -> Double
    var duration: Double
    /// The next song in the queue, for the peek.
    var next: SkinSong?
    var actions: SkinActions
    /// The eras around the playing one in Home's order, at most two: the farther first, the nearest last
    /// (SkinModelFactory.neighbourAlbums). Worked out only when called, so looks without ribbons pay nothing.
    /// `era.tint` is nil: wrap a ribbon in CoverTintReader for its colour.
    var neighbours: () -> [HomeEra] = { [] }
    /// The tracker's facts for the playing era (Core/TrackerFacts.swift): counts, dated timeline, every song row with
    /// leak date, type, quality and versions. nil when no tracker has this era. Worked out only when called: call it
    /// once per song (in `.task(id: song?.id)` after `prepareTracker`), never in `body`. The playing song's row is
    /// `facts.song(matching: song.title)`, its versions `facts.versions(of: row)`.
    var tracker: () -> EraFacts? = { nil }
    /// Reads the trackers' saved copies from disk (no network), so `tracker()` has them even when no tracker page was
    /// opened since launch.
    var prepareTracker: () async -> Void = {}
    /// "3 of 22" when the queue holds 2+ songs, else nil (hide it).
    var queuePosition: String? = nil
    /// The same as numbers, for looks that draw the queue (Pocket's tick ring): songs in it, and the playing one.
    var queueCount: Int = 0
    var queueIndex: Int = 0
    /// "Lossless" / "Hi-Res Lossless", nil for other formats.
    var qualityBadge: String? = nil
    /// How many songs the playing song's album has, nil when the album is not known.
    var trackTotal: Int? = nil
}

/// What the Case album's booklet holds.
struct SkinBooklet {
    /// The library (or moving) cover first, then the era picture, the art's alternate covers, the owner's own pictures.
    var covers: [SkinBookletCover]
    /// The tracker era's write-up in paragraphs; empty when there is none.
    var story: [String]
    /// "Recorded 2018, leaked 2020"; nil when unknown.
    var timeline: String?
    var credits: [BookletCredit]

    /// The row's text; nil = no row.
    var line: String? {
        SkinText.bookletLine(covers: covers.count, story: !story.isEmpty, credits: !credits.isEmpty)
    }
}

/// One page of covers in the booklet.
struct SkinBookletCover: Identifiable {
    enum Picture {
        case main              // draw with SkinArtView(era:, slot: .cover)
        case art(ArtAsset)     // draw with ArtAssetView
        case file(URL)         // one of the owner's pictures on the phone (AltCoverStore.loadImage)
    }
    var id: String
    /// "Cover", "Era picture", "Alternate cover 1", "Your picture 1".
    var caption: String
    var picture: Picture
}

/// The album page.
struct AlbumScreenModel {
    /// Album.id
    var albumID: String
    var era: SkinEraArt
    /// Ready-made fact lines, first is the main one: "21 songs, 1 hr 2 min" (SkinText.albumFacts), then
    /// "Released 2026" when the year is known.
    var facts: [String]
    var tracks: [SkinSong]
    /// The playing song's id when it is on this album.
    var playingID: String?
    var isPlaying: Bool
    /// Play the album from track index i (as the classic page's row tap).
    var play: (Int) -> Void
    var playAll: () -> Void
    var shuffle: () -> Void
    /// Pop back (nil when the page is the root of its stack).
    var back: (() -> Void)?
    /// The album's booklet. Worked out only when called (it reads the tracker), so call it once when the page
    /// appears, not in `body`.
    var booklet: () -> SkinBooklet? = { nil }
    /// Reads the trackers' saved copies from disk (no network), so a `booklet()` or `tracker()` after it has the
    /// story, credits and facts even when no tracker page was opened since launch.
    var prepareBooklet: () async -> Void = {}
    /// The tracker's facts for this era (see NowPlayingScreenModel.tracker), nil when no tracker has it. Call it once
    /// when the page appears, after `prepareBooklet`, not in `body`. A track's row is `facts.song(matching: title)`.
    var tracker: () -> EraFacts? = { nil }
    /// Seconds played of the playing song. Not published: read it inside SkinProgressReader.
    var elapsed: () -> Double = { 0 }
    /// The playing song's length in seconds (0 when nothing plays).
    var playingDuration: Double = 0
}

/// One era on Home.
struct HomeEra: Identifiable {
    /// Album.id
    var id: String
    var era: SkinEraArt
    var songCount: Int
    var year: Int?
    var isPlaying: Bool
}

/// Home.
struct HomeScreenModel {
    /// Newest first (year, then addedAt).
    var eras: [HomeEra]
    /// The same id means exactly the same `eras`, so a look can remember what it worked out from them (Kit/Memo.swift).
    /// The default is new for every model: then nothing is ever remembered wrongly.
    var erasID = UUID()
    /// The playing era and song, nil when nothing plays.
    var playing: SkinEraArt?
    var playingSong: SkinSong?
    var isPlaying: Bool
    var totalSongs: Int
    /// The artist's name for the header (drawn as text in the look's font).
    var artistName: String
    var openAlbum: (String) -> Void
    var openSearch: () -> Void
    var openSettings: () -> Void
    var playPause: () -> Void
    /// Opens Now Playing (the skin's mini-player taps it).
    var openNowPlaying: () -> Void
    /// Switches the app to the Albums tab (the skin's Library item).
    var openLibrary: () -> Void
    /// Plays an era (HomeEra.id) from its first song, in order.
    var playEra: (String) -> Void = { _ in }
    /// Smart shuffle of the whole library; does nothing when it is empty.
    var shuffleAll: () -> Void = {}
    /// Opens the AR album shelf (full screen), like the Shelf button on classic's Albums page.
    var openShelf: () -> Void = {}
    /// Pushes the "Made for you" page (mixes and Release radar).
    var openMadeForYou: () -> Void = {}
    /// The tracker's facts per era, keyed by HomeEra.id; eras no tracker has are missing. Worked out only when
    /// called: call it once when Home appears (after `prepareTracker`), never in `body`.
    /// For "on this day": TrackerFacts.onThisDay(month:day:year:eras:) with the facts in `eras` order.
    var tracker: () -> [String: EraFacts] = { [:] }
    /// Reads the trackers' saved copies from disk (no network) before the first `tracker()`.
    var prepareTracker: () async -> Void = {}
    /// Seconds played of the playing song. Not published: read it inside SkinProgressReader.
    var elapsed: () -> Double = { 0 }
    /// The playing song's length in seconds (0 when nothing plays).
    var playingDuration: Double = 0
}

// MARK: samples (previews, thumbnails before anything plays, empty states)

extension SkinEraArt {
    static let sample = SkinEraArt(title: "Gufy", albumTitle: "Gufy", artist: "Gufy", art: nil, thumb: nil,
                                   tint: RGBColor(r: 0.32, g: 0.62, b: 0.66))
}

extension SkinSong {
    static let sample = SkinSong(id: "sample", title: "Nothing playing", version: nil, credit: "Pick a song",
                                 artist: "Gufy", album: "Gufy", duration: 210, number: 1, bpm: nil,
                                 quality: nil, year: nil, thumb: nil)
}

extension NowPlayingScreenModel {
    static let sample = NowPlayingScreenModel(song: .sample, era: .sample, isPlaying: false, isLiked: false,
                                              levels: nil, elapsed: { 72 }, duration: 210, next: nil, actions: .none)
}

extension AlbumScreenModel {
    static let sample = AlbumScreenModel(albumID: "sample", era: .sample, facts: ["1 song, 4 min"], tracks: [.sample],
                                         playingID: nil, isPlaying: false, play: { _ in }, playAll: {}, shuffle: {}, back: nil)
}

extension HomeScreenModel {
    static let sample = HomeScreenModel(eras: [HomeEra(id: "sample", era: .sample, songCount: 1, year: nil, isPlaying: false)],
                                        playing: nil, playingSong: nil, isPlaying: false, totalSongs: 1, artistName: "Gufy",
                                        openAlbum: { _ in }, openSearch: {}, openSettings: {}, playPause: {},
                                        openNowPlaying: {}, openLibrary: {})
}
