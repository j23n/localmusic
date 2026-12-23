import Foundation
import SyncKit

/// Writes songs and playlists to a folder as ordinary files, so that other
/// apps can use them: each audio file as it was imported, under
/// `<artist>/<album>/`, and each playlist as an `.m3u8` file.
///
/// Importing the folder again finds the same songs and playlists.
struct LibraryExporter: Sendable {
    struct Progress: Sendable, Equatable {
        var completed: Int
        var total: Int
    }

    struct Summary: Sendable, Equatable {
        /// The new folder with everything in it.
        var folder: URL
        var songs = 0
        var playlists = 0
        /// The titles of songs that couldn't be written, because their audio
        /// isn't on this device and can't be had now, or is damaged.
        var failed: [String] = []
    }

    let engine: SyncEngine

    /// Writes into a new folder inside `parent`, so nothing there is replaced.
    /// Songs that aren't on this device are fetched first, and removed again.
    func run(_ tracks: [Track], playlists: [Playlist], into parent: URL,
             onProgress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> Summary {
        let folder = try Self.makeFolder(in: parent)
        let paths = Self.paths(for: tracks)
        var summary = Summary(folder: folder), written: [EntityID: Track] = [:]
        onProgress(Progress(completed: 0, total: tracks.count))
        for (index, track) in tracks.enumerated() {
            try Task.checkCancellation()
            if let path = paths[track.id] {
                do {
                    try await write(track, to: folder.appendingPathComponent(path))
                    written[track.id] = track
                } catch where error is SyncError || error is ObjectStoreError {
                    // Anything else, such as a full disk, would fail for the
                    // other songs too.
                    Log.library.error("Couldn't export a song: \(error)")
                    summary.failed.append(track.title)
                }
            }
            onProgress(Progress(completed: index + 1, total: tracks.count))
        }
        summary.songs = written.count

        var names = UniquePaths()
        for playlist in playlists {
            let name = names.claim(FileName.component(playlist.name, or: "Playlist"), fileExtension: "m3u8")
            let songs = playlist.entries.compactMap { entry in
                written[entry.track].flatMap { track in paths[track.id].map { (track, $0) } }
            }
            try Self.m3u8(songs).write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
            summary.playlists += 1
        }
        return summary
    }

    /// Writes one song to a file that isn't there yet.
    func write(_ track: Track, to file: URL) async throws {
        let wasElsewhere = !engine.isOnDevice(track.audio)
        if wasElsewhere { try await engine.download(track.audio) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await engine.export(track.audio, to: file)
        // It stays when it isn't safe elsewhere.
        if wasElsewhere { _ = try? await engine.evict(track.audio) }
    }

    private static func makeFolder(in parent: URL) throws -> URL {
        var number = 1
        while true {
            let folder = parent.appendingPathComponent("LocalMusic Export" + (number == 1 ? "" : " \(number)"), isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                return folder
            } catch CocoaError.fileWriteFileExists {
                number += 1
            }
        }
    }

    /// Where each song goes in the folder.
    static func paths(for tracks: [Track]) -> [EntityID: String] {
        var paths = UniquePaths(), result: [EntityID: String] = [:]
        for track in tracks where result[track.id] == nil {
            let path = [
                FileName.component(track.artist, or: "Unknown Artist"),
                FileName.component(track.album, or: "Unknown Album"),
                FileName.component(track.title, or: "Song")
            ].joined(separator: "/")
            result[track.id] = paths.claim(path, fileExtension: track.fileExtension)
        }
        return result
    }

    static func m3u8(_ songs: [(track: Track, path: String)]) -> String {
        var lines = ["#EXTM3U"]
        for (track, path) in songs {
            let name = "\(track.artist) - \(track.title)".components(separatedBy: .newlines).joined(separator: " ")
            lines.append("#EXTINF:\(Int(track.duration.rounded())),\(name)")
            // Players take a line that starts with `#` for a comment.
            lines.append(path.hasPrefix("#") ? "./" + path : path)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Gives out paths, each only once. Most disks don't tell upper from
    /// lower case.
    private struct UniquePaths {
        private var taken: Set<String> = []

        mutating func claim(_ path: String, fileExtension: String) -> String {
            let suffix = fileExtension.isEmpty ? "" : "." + fileExtension
            var candidate = path + suffix, number = 2
            while !taken.insert(candidate.lowercased()).inserted {
                candidate = "\(path) \(number)\(suffix)"
                number += 1
            }
            return candidate
        }
    }
}

enum FileName {
    /// `text` as the name of a file or folder, or `fallback` when nothing of
    /// it can be used.
    static func component(_ text: String, or fallback: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        let trimmed = CharacterSet(charactersIn: ".").union(.whitespaces)
        var name = text.components(separatedBy: forbidden).joined(separator: "-").trimmingCharacters(in: trimmed)
        // A name may have 255 bytes, and a number and an extension follow.
        while name.utf8.count > 200 { name.removeLast() }
        name = name.trimmingCharacters(in: trimmed)
        return name.isEmpty ? fallback : name
    }
}
