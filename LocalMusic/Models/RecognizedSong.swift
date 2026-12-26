import Foundation

/// A song that Shazam recognized. The app shows it and doesn't keep it.
struct RecognizedSong: Equatable, Sendable {
    var title: String
    var artist: String
    var artwork: URL?
    /// The song's page in Apple Music. Apple's terms ask for the link wherever
    /// the song is shown.
    var appleMusic: URL?

    /// The same song in the library, going by its title and artist.
    func track(in tracks: [Track]) -> Track? {
        func isSame(_ one: String, _ other: String) -> Bool {
            one.compare(other, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
        }
        return tracks.first { isSame($0.title, title) && isSame($0.artist, artist) }
    }
}
