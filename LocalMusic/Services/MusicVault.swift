import Automerge
import CryptoKit
import Foundation
import SyncKit

/// The library in SyncKit: one entity per song and one per playlist, with a
/// song's audio and artwork as blobs. Everything on this device is encrypted.
///
/// | Entity | Fields |
/// | --- | --- |
/// | `track:<SHA-256 of the file>` | `title`, `artist`, `album`, `duration`, `type`, `addedAt`, `lyrics`, `synced-lyrics` (JSON), `blob.audio`, `blob.artwork` |
/// | `playlist:<UUID>` | `name`, `source`, `songs`: a map from an entry's ID to its `track` and `position` |
///
/// Other devices may run another version of the app: don't change what a field
/// means, and add a new one instead.
struct MusicVault: Sendable {
    /// Names the app in the vault and salts its codes, so it never changes.
    static let app = SyncApp(id: "com.j23n.localmusic.app")

    let engine: SyncEngine

    // MARK: - Songs

    /// The ID that the audio file at `url` has as a song.
    static func trackID(forFileAt url: URL) throws -> EntityID {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: part)
        }
        let hash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard let id = EntityID(kind: Track.kind, name: hash) else { throw CocoaError(.fileReadUnknown) }
        return id
    }

    func tracks() async throws -> [Track] {
        var result: [Track] = []
        for id in try await engine.entities(kind: Track.kind) {
            if let track = try await track(id) { result.append(track) }
        }
        return result
    }

    /// `nil` when the song was deleted, or its audio wasn't added yet.
    func track(_ id: EntityID) async throws -> Track? {
        try await engine.read(id) { try Self.track(id, in: $0) } ?? nil
    }

    func lyrics(of id: EntityID) async throws -> TrackLyrics? {
        try await engine.read(id) { document in
            let synced = try document.text(Field.syncedLyrics).flatMap {
                try? JSONDecoder().decode([SyncedLyricLine].self, from: Data($0.utf8))
            }
            return TrackLyrics(unsynced: try document.text(Field.lyrics), synced: synced)
        }
    }

    /// Adds a song. Its audio goes in last: a song without it doesn't count,
    /// so an import that stops halfway is done again the next time.
    ///
    /// - Parameter artwork: where to find the artwork. Songs of one album
    ///   share it.
    func addSong(_ id: EntityID, fileAt url: URL, metadata: SongMetadata, artwork: SharedArtwork) async throws -> Track? {
        if let data = metadata.artwork {
            try await artwork.attach(data, to: id, in: engine)
        }
        let synced = try metadata.lyrics.synced.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        try await engine.edit(id) { document in
            try document.set(Field.title, .String(metadata.title))
            try document.set(Field.artist, .String(metadata.artist))
            try document.set(Field.album, .String(metadata.album))
            try document.set(Field.duration, .F64(metadata.duration))
            try document.set(Field.type, .String(url.pathExtension.lowercased()))
            try document.set(Field.addedAt, .Timestamp(Date()))
            try document.set(Field.lyrics, metadata.lyrics.unsynced.map { .String($0) })
            try document.set(Field.syncedLyrics, synced.map { .String($0) })
        }
        try await engine.attach(url, to: id, as: Field.audio)
        return try await track(id)
    }

    /// Deletes songs on every device, and takes them out of the playlists.
    func deleteSongs(_ ids: Set<EntityID>) async throws {
        var changes: [(id: EntityID, change: @Sendable (Document) throws -> Void)] = []
        for playlist in try await playlists() {
            let gone = Set(playlist.entries.filter { ids.contains($0.track) }.map(\.id))
            if !gone.isEmpty { changes.append((playlist.id, { try Self.remove(gone, from: $0) })) }
        }
        try await engine.edit(changes, deleting: Array(ids))
    }

    // MARK: - Playlists

    func playlists() async throws -> [Playlist] {
        var result: [Playlist] = []
        for id in try await engine.entities(kind: Playlist.kind) {
            if let playlist = try await playlist(id) { result.append(playlist) }
        }
        return result
    }

    func playlist(_ id: EntityID) async throws -> Playlist? {
        try await engine.read(id) { try Self.playlist(id, in: $0) }
    }

    /// The files that playlists were imported from, by their paths in the
    /// folder.
    func importedPlaylists() async throws -> Set<String> {
        var result: Set<String> = []
        for id in try await engine.entities(kind: Playlist.kind) {
            if let source = try await engine.read(id, { try $0.text(Field.source) }) ?? nil { result.insert(source) }
        }
        return result
    }

    /// - Parameter source: the path of the file it was imported from.
    func create(_ playlist: Playlist, source: String? = nil) async throws {
        try await engine.edit(playlist.id) { document in
            try document.set(Field.name, .String(playlist.name))
            try document.set(Field.source, source.map { .String($0) })
            // Only this device creates the playlist, because its name is
            // random. So the map is made once.
            let songs = try document.putObject(obj: .ROOT, key: Field.songs, ty: .Map)
            try Self.put(playlist.entries, into: songs, of: document)
        }
    }

    func add(_ entries: [Playlist.Entry], to id: EntityID) async throws {
        try await engine.edit(id) { document in
            guard let songs = try document.map(Field.songs) else { return }
            try Self.put(entries, into: songs, of: document)
        }
    }

    func remove(_ entries: Set<String>, from id: EntityID) async throws {
        try await engine.edit(id) { try Self.remove(entries, from: $0) }
    }

    /// Moves entries. One that another device removed stays removed.
    func setPositions(_ positions: [String: Double], in id: EntityID) async throws {
        try await engine.edit(id) { document in
            guard let songs = try document.map(Field.songs) else { return }
            for (entry, position) in positions {
                guard case .Object(let object, .Map)? = try document.get(obj: songs, key: entry) else { continue }
                try document.put(obj: object, key: Field.position, value: .F64(position))
            }
        }
    }

    func deletePlaylist(_ id: EntityID) async throws {
        try await engine.delete(id)
    }

    // MARK: - Documents

    private enum Field {
        static let title = "title", artist = "artist", album = "album", duration = "duration"
        static let type = "type", addedAt = "addedAt", lyrics = "lyrics", syncedLyrics = "synced-lyrics"
        /// Names of blobs. SyncKit keeps them in `blob.<name>`.
        static let audio = "audio", artwork = "artwork"
        static let name = "name", source = "source", songs = "songs"
        static let track = "track", position = "position"
    }

    private static func track(_ id: EntityID, in document: Document) throws -> Track? {
        guard let audio = try document.text("blob." + Field.audio).flatMap({ BlobReference($0) }) else { return nil }
        let hasLyrics = try document.text(Field.lyrics) != nil || document.text(Field.syncedLyrics) != nil
        return Track(
            id: id,
            title: try document.text(Field.title) ?? "Unknown Title",
            artist: try document.text(Field.artist) ?? SongMetadata.unknownArtist,
            album: try document.text(Field.album) ?? SongMetadata.unknownAlbum,
            duration: try document.number(Field.duration) ?? 0,
            fileExtension: try document.text(Field.type) ?? "",
            audio: audio,
            artwork: try document.text("blob." + Field.artwork).flatMap { BlobReference($0) },
            hasLyrics: hasLyrics
        )
    }

    private static func playlist(_ id: EntityID, in document: Document) throws -> Playlist {
        var entries: [Playlist.Entry] = []
        if let songs = try document.map(Field.songs) {
            for key in document.keys(obj: songs) {
                guard case .Object(let object, .Map)? = try document.get(obj: songs, key: key),
                      let track = try document.text(Field.track, of: object).flatMap({ EntityID($0) }) else { continue }
                entries.append(.init(id: key, track: track, position: try document.number(Field.position, of: object) ?? 0))
            }
        }
        return Playlist(id: id, name: try document.text(Field.name) ?? "Playlist", entries: entries)
    }

    private static func put(_ entries: [Playlist.Entry], into songs: ObjId, of document: Document) throws {
        for entry in entries {
            let object = try document.putObject(obj: songs, key: entry.id, ty: .Map)
            try document.put(obj: object, key: Field.track, value: .String(entry.track.description))
            try document.put(obj: object, key: Field.position, value: .F64(entry.position))
        }
    }

    private static func remove(_ entries: Set<String>, from document: Document) throws {
        guard let songs = try document.map(Field.songs) else { return }
        for entry in entries where try document.get(obj: songs, key: entry) != nil {
            try document.delete(obj: songs, key: entry)
        }
    }
}

/// Attaches artwork during one import, and has songs with the same picture
/// share one blob.
actor SharedArtwork {
    private var references: [Data: Task<BlobReference, any Error>] = [:]

    func attach(_ data: Data, to id: EntityID, in engine: SyncEngine) async throws {
        let hash = Data(SHA256.hash(data: data))
        if let first = references[hash], let reference = try? await first.value {
            try await engine.edit(id) { document in
                try document.set("blob.artwork", .String(reference.description))
            }
            return
        }
        let task = Task {
            // SyncKit reads blobs from files.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: file) }
            try data.write(to: file)
            return try await engine.attach(file, to: id, as: "artwork")
        }
        references[hash] = task
        _ = try await task.value
    }
}

private extension Document {
    func text(_ key: String, of object: ObjId = .ROOT) throws -> String? {
        guard case .Scalar(.String(let text))? = try get(obj: object, key: key) else { return nil }
        return text
    }

    func number(_ key: String, of object: ObjId = .ROOT) throws -> Double? {
        switch try get(obj: object, key: key) {
        case .Scalar(.F64(let value))?: value
        case .Scalar(.Int(let value))?: Double(value)
        case .Scalar(.Uint(let value))?: Double(value)
        default: nil
        }
    }

    func map(_ key: String) throws -> ObjId? {
        guard case .Object(let object, .Map)? = try get(obj: .ROOT, key: key) else { return nil }
        return object
    }

    /// Sets a field of the root, or deletes it for `nil`. Writes nothing when
    /// it's the same already, because every write stays in the history.
    func set(_ key: String, _ value: ScalarValue?) throws {
        let old = try get(obj: .ROOT, key: key)
        if let value {
            if old != .Scalar(value) { try put(obj: .ROOT, key: key, value: value) }
        } else if old != nil {
            try delete(obj: .ROOT, key: key)
        }
    }
}
