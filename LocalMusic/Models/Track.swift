import Foundation
import SyncKit

/// A song in the library: the fields that lists and the player show. Its
/// audio, artwork and lyrics stay in SyncKit and are read when they're needed.
///
/// The ID is `track:<SHA-256 of the audio file>`, so importing a file again,
/// or on another device, finds the same song.
struct Track: Identifiable, Hashable, Sendable {
    static let kind = "track"

    let id: EntityID
    var title: String
    var artist: String
    var album: String
    /// In seconds.
    var duration: Double
    /// The imported file's extension, such as `mp3`. It says how to decode
    /// the audio.
    var fileExtension: String
    var audio: BlobReference
    var artwork: BlobReference?
    var hasLyrics: Bool
}

extension Collection where Element == Track {
    var byTitle: [Track] {
        sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}
