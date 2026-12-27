import AppIntents
import CoreSpotlight

// What Siri, Shortcuts and Spotlight see of the library: small value types made from the
// library index. Ids are the app's own ids (Album.id, Artist.name, Playlist.key), so an
// entity can always be turned back into the real thing through AppServices.app?.index.
// The queries (AlbumQuery, ArtistQuery, PlaylistQuery) live in EntityQueries.swift.

struct AlbumEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Album"
    static let defaultQuery = AlbumQuery()

    let id: String
    let title: String
    let artist: String

    init(id: String, title: String, artist: String) {
        self.id = id
        self.title = title
        self.artist = artist
    }

    init(_ album: Album) {
        self.init(id: album.id, title: album.title, artist: album.artist)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(artist)")
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.album = title
        set.artist = artist
        return set
    }
}

struct ArtistEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Artist"
    static let defaultQuery = ArtistQuery()

    let id: String          // the artist's name
    let albumCount: Int

    init(id: String, albumCount: Int) {
        self.id = id
        self.albumCount = albumCount
    }

    init(_ artist: Artist) {
        self.init(id: artist.name, albumCount: artist.albums.count)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", subtitle: albumCount == 1 ? "1 album" : "\(albumCount) albums")
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.artist = id
        return set
    }
}

struct PlaylistEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static let defaultQuery = PlaylistQuery()

    let id: String          // Playlist.key
    let title: String
    let songCount: Int

    init(id: String, title: String, songCount: Int) {
        self.id = id
        self.title = title
        self.songCount = songCount
    }

    init(_ playlist: Playlist) {
        self.init(id: playlist.key, title: playlist.title, songCount: playlist.tracks.count)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: songCount == 1 ? "1 song" : "\(songCount) songs")
    }
}

// The "Made for you" mixes. Raw values are Mix.id.
enum MixKind: String, AppEnum {
    case onRepeat = "onrepeat"
    case daily
    case discover
    case rediscover = "rediscover"
    case deepCuts = "deepcuts"
    case liked = "liked"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mix"
    static let caseDisplayRepresentations: [MixKind: DisplayRepresentation] = [
        .onRepeat: "On repeat",
        .daily: "Daily mix",
        .discover: "Discover",
        .rediscover: "Rediscover",
        .deepCuts: "Deep cuts",
        .liked: "Liked songs",
    ]
}
