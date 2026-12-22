import Foundation
import SyncKit
@testable import LocalMusic

/// Shared helpers for building lightweight `Track` values without a vault.
/// Their audio doesn't exist.
enum Fixtures {

    static func track(
        title: String,
        artist: String = "Artist",
        album: String = "Album",
        duration: Double = 180
    ) -> Track {
        let name = UUID().uuidString.lowercased()
        let hash = String(repeating: "0", count: 64)
        return Track(
            id: EntityID(kind: Track.kind, name: name)!,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            fileExtension: "mp3",
            audio: BlobReference("\(name)/\(name)/1/\(hash)")!,
            artwork: nil,
            hasLyrics: false
        )
    }

    /// Generates `count` tracks with deterministic titles "T0", "T1", ….
    static func tracks(_ count: Int) -> [Track] {
        (0..<count).map { track(title: "T\($0)") }
    }
}
