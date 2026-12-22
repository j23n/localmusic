import Foundation
import SyncKit

/// Where the app's files are on this device.
enum LibraryFolder {
    /// SyncKit's encrypted copy of the library.
    static func url() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("SyncKit", isDirectory: true)
    }

    static func remove() throws {
        let folder = try url()
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    /// Deletes what earlier versions of the app cached in readable files. It
    /// all came from the audio files, which stay in the person's folder.
    static func removeOldFiles() {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        for name in ["library.json", "Artwork", "Lyrics"] {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(name))
        }
        UserDefaults.standard.removeObject(forKey: "lastSynced")
        SharedSong.removeAll()
    }
}

/// A readable copy of a song, for the share sheet.
enum SharedSong {
    private static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Shared", isDirectory: true)
    }

    /// Writes the copy. It stays until the next one, or until the app starts
    /// again, because another app may take a while to read it.
    static func export(_ track: Track, from engine: SyncEngine) async throws -> URL {
        removeAll()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(fileName(for: track))
        try await engine.export(track.audio, to: file)
        return file
    }

    static func removeAll() { try? FileManager.default.removeItem(at: folder) }

    /// The title, without what a file name can't have.
    static func fileName(for track: Track) -> String {
        let title = track.title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
        let name = title.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces)).prefix(100)
        return (name.isEmpty ? "Song" : String(name)) + (track.fileExtension.isEmpty ? "" : "." + track.fileExtension)
    }
}
