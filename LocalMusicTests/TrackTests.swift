import Foundation
import Testing
@testable import LocalMusic

struct TrackTests {

    // MARK: - RepeatMode

    @Test func repeatMode_rawValueRoundTrip() {
        for mode in RepeatMode.allCases {
            #expect(RepeatMode(rawValue: mode.rawValue) == mode)
        }
    }

    // MARK: - TrackLyrics

    @Test func trackLyrics_isEmpty() {
        #expect(TrackLyrics(unsynced: nil, synced: nil).isEmpty)
        #expect(TrackLyrics(unsynced: "", synced: []).isEmpty)
        #expect(!TrackLyrics(unsynced: "lyrics", synced: nil).isEmpty)
        #expect(!TrackLyrics(
            unsynced: nil,
            synced: [SyncedLyricLine(timestamp: 0, text: "hi")]
        ).isEmpty)
    }

    @Test func trackLyrics_codableRoundTrip() throws {
        let original = TrackLyrics(
            unsynced: "verse one\nverse two",
            synced: [
                SyncedLyricLine(timestamp: 1.0, text: "first"),
                SyncedLyricLine(timestamp: 2.0, text: "second")
            ]
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TrackLyrics.self, from: data)
        #expect(decoded == original)
    }

    // MARK: - SyncedLyricLine

    @Test func syncedLyricLine_idMatchesTimestamp() {
        let line = SyncedLyricLine(timestamp: 12.5, text: "test")
        #expect(line.id == 12.5)
    }
}
