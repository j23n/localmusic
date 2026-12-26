import Foundation
import SyncKit

/// Where the app's files are on this device.
enum LibraryFolder {
    /// SyncKit's encrypted copy of the library.
    static func url() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        #if os(macOS)
        // A build without the sandbox shares this folder with other apps.
        return support.appendingPathComponent("LocalMusic/SyncKit", isDirectory: true)
        #else
        return support.appendingPathComponent("SyncKit", isDirectory: true)
        #endif
    }

    /// Where SyncKit keeps the list of files in a storage service, encrypted.
    static var services: URL {
        #if os(macOS)
        URL.applicationSupportDirectory.appending(path: "LocalMusic/Service", directoryHint: .isDirectory)
        #else
        URL.applicationSupportDirectory.appending(path: "Service", directoryHint: .isDirectory)
        #endif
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

    /// Forgets the folder that earlier versions synced through, and what they
    /// noted about sync.
    static func removeOldSettings() {
        for key in ["syncPlace", "syncFolderBookmark", "recoveryCodeChanged", "syncTroubleSince", "returnedEntities"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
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

    /// The song's title with its extension.
    static func fileName(for track: Track) -> String {
        FileName.component(track.title, or: "Song") + (track.fileExtension.isEmpty ? "" : "." + track.fileExtension)
    }
}
