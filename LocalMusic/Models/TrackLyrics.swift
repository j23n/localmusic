import Foundation

/// A song's lyrics: plain text, lines with times, or both.
struct TrackLyrics: Codable, Hashable, Sendable {
    var unsynced: String?
    var synced: [SyncedLyricLine]?

    var isEmpty: Bool {
        (unsynced?.isEmpty ?? true) && (synced?.isEmpty ?? true)
    }
}
