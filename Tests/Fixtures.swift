import Foundation

// Scrubbed sample Plex replies: made-up names, keys, ids and example.invalid addresses.
// No real tokens, server ids, names or addresses.
enum Fixtures {
    static let pin = #"{"id": 123456, "code": "abcd1234efgh", "authToken": null}"#
    static let pinApproved = #"{"id": 123456, "code": "abcd1234efgh", "authToken": "fake-account-token"}"#

    // Two servers and a player, as plex.tv's resources list them.
    static let resources = #"""
    [
      {"name": "Home", "provides": "server", "clientIdentifier": "machine-a", "accessToken": "fake-server-token",
       "publicAddressMatches": true,
       "connections": [
         {"uri": "https://relay.example.invalid:8443", "local": false, "relay": true},
         {"uri": "https://public.example.invalid:32400/", "local": false, "relay": false},
         {"uri": "https://lan-one.example.invalid:32400", "local": true, "relay": false}
       ]},
      {"name": "Friend", "provides": "server", "clientIdentifier": "machine-b",
       "publicAddressMatches": false,
       "connections": [
         {"uri": "https://friend-lan.example.invalid:32400", "local": true, "relay": false},
         {"uri": "https://friend-public.example.invalid:32400", "local": false, "relay": false}
       ]},
      {"name": "Phone", "provides": "client,player", "connections": []}
    ]
    """#

    static func identity(_ machine: String) -> String {
        return #"{"MediaContainer": {"size": 0, "machineIdentifier": "\#(machine)"}}"#
    }

    static let sections = #"""
    {"MediaContainer": {"size": 3, "Directory": [
      {"key": "1", "type": "movie", "title": "Films"},
      {"key": "4", "type": "artist", "title": "Music"},
      {"key": "7", "type": "artist", "title": "Live"}
    ]}}
    """#

    // One full track, as in the desktop player's test.
    static let track = #"""
    {"ratingKey": "4521", "title": "Gold Fronts", "grandparentTitle": "Some Artist",
     "parentTitle": "Second Album", "parentRatingKey": "88", "index": 3, "parentIndex": 1, "duration": 183500,
     "originalTitle": "Some Artist & Friend", "parentThumb": "/library/metadata/88/thumb/1",
     "year": 2021, "addedAt": 1700000000,
     "Genre": [{"tag": "Hip-Hop"}, {"tag": " Trap "}, {"tag": ""}],
     "Media": [{"container": "flac", "audioCodec": "flac", "bitrate": 900,
       "Part": [{"key": "/library/parts/9/1/file.flac",
         "Stream": [{"bitDepth": 16, "samplingRate": 44100}]}]}]}
    """#

    // A page of `count` simple tracks starting at key `start`, with a total size.
    static func tracksPage(start: Int, count: Int, total: Int) -> String {
        var items: [String] = []
        for i in start..<(start + count) {
            items.append(#"{"ratingKey": "\#(i)", "title": "Song \#(i)", "grandparentTitle": "Artist", "parentTitle": "Album \#(i / 10)", "parentRatingKey": "a\#(i / 10)", "index": \#(i % 10 + 1), "Media": [{"Part": [{"key": "/library/parts/\#(i)/file.mp3"}]}]}"#)
        }
        return #"{"MediaContainer": {"size": \#(count), "totalSize": \#(total), "Metadata": [\#(items.joined(separator: ","))]}}"#
    }

    static let playlists = #"""
    {"MediaContainer": {"size": 2, "Metadata": [
      {"ratingKey": "500", "title": "Road Trip", "playlistType": "audio"},
      {"ratingKey": "501", "title": "Broken List", "playlistType": "audio"}
    ]}}
    """#

    static let playlistItems = #"""
    {"MediaContainer": {"size": 2, "Metadata": [
      {"ratingKey": "11", "title": "One", "Media": [{"Part": [{"key": "/library/parts/11/file.mp3"}]}]},
      {"ratingKey": "12", "title": "Two", "Media": [{"Part": [{"key": "/library/parts/12/file.mp3"}]}]}
    ]}}
    """#

    static let metadata = #"""
    {"MediaContainer": {"Metadata": [{"ratingKey": "4521", "title": "Gold Fronts",
      "thumb": "/library/metadata/4521/thumb/2", "grandparentThumb": "/library/metadata/77/thumb/3"}]}}
    """#
}
