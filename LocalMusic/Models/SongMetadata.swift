import Foundation

/// What an audio file says about itself, read once when it's imported.
struct SongMetadata: Sendable {
    static let unknownArtist = "Unknown Artist"
    static let unknownAlbum = "Unknown Album"

    var title: String
    var artist = Self.unknownArtist
    var album = Self.unknownAlbum
    /// In seconds.
    var duration: Double = 0
    var artwork: Data?
    var lyrics = TrackLyrics()
}
