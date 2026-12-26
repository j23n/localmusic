import Foundation
import SyncKit

/// Copies the songs and playlists of a folder into the library. Songs that
/// are there already are skipped, so importing the same folder again adds
/// only what's new, and goes on where an import stopped.
struct FolderImporter: Sendable {
    struct Progress: Sendable, Equatable {
        var completed: Int
        var total: Int
    }

    struct Summary: Sendable, Equatable {
        var added = 0
        var alreadyThere = 0
        var failed = 0
        var playlists = 0
        /// Places in imported playlists whose files weren't in the folder.
        var missingInPlaylists = 0
    }

    enum Failure: Error { case inaccessible }

    /// Reading and encrypting go in parallel, but each open file counts
    /// toward the app's limit.
    private static let concurrency = 4

    let vault: MusicVault

    /// Security-scoped access to `folder` must be active.
    func run(_ folder: URL, onProgress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> Summary {
        guard let files = await Self.audioFiles(in: folder) else { throw Failure.inaccessible }
        try Task.checkCancellation()
        Log.scan.info("Importing \(files.count) audio files from \(folder.lastPathComponent)")
        let imported = try await importSongs(files, onProgress: onProgress)
        try Task.checkCancellation()
        var summary = imported.summary
        try await importPlaylists(in: folder, songs: imported.songs, &summary)
        return summary
    }

    /// Imports these files, without playlists. When it's cancelled, it returns
    /// what it did until then.
    ///
    /// - Returns: what it did, and the songs by the paths of their files.
    func importSongs(
        _ files: [URL], onProgress: @escaping @Sendable (Progress) -> Void = { _ in }
    ) async throws -> (summary: Summary, songs: [String: EntityID]) {
        onProgress(Progress(completed: 0, total: files.count))
        let session = Session(known: Set(try await vault.tracks().map(\.id)))
        var summary = Summary(), ids: [String: EntityID] = [:], completed = 0
        await withTaskGroup(of: (URL, Outcome).self) { group in
            var remaining = files.makeIterator()
            func startNext() {
                guard !Task.isCancelled, let file = remaining.next() else { return }
                group.addTask { (file, await importFile(file, session)) }
            }
            for _ in 0..<Self.concurrency { startNext() }
            for await (file, outcome) in group {
                switch outcome {
                case .added(let id):
                    summary.added += 1
                    ids[file.standardized.path] = id
                case .alreadyThere(let id):
                    summary.alreadyThere += 1
                    ids[file.standardized.path] = id
                case .failed:
                    summary.failed += 1
                }
                completed += 1
                if completed % 10 == 0 || completed == files.count {
                    onProgress(Progress(completed: completed, total: files.count))
                }
                startNext()
            }
        }
        return (summary, ids)
    }

    private static func audioFiles(in folder: URL) async -> [URL]? {
        let walk = Task.detached(priority: .userInitiated) { MetadataLoader.collectAudioFiles(in: folder) }
        return await withTaskCancellationHandler { await walk.value } onCancel: { walk.cancel() }
    }

    // MARK: - Songs

    private enum Outcome: Sendable {
        case added(EntityID)
        case alreadyThere(EntityID)
        case failed
    }

    /// What the files of one import share.
    private actor Session {
        let artwork = SharedArtwork()
        private var known: Set<EntityID>

        init(known: Set<EntityID>) { self.known = known }

        /// Whether nobody has this song yet. From then on, the caller does.
        func claim(_ id: EntityID) -> Bool { known.insert(id).inserted }
    }

    private func importFile(_ file: URL, _ session: Session) async -> Outcome {
        do {
            let id = try MusicVault.trackID(forFileAt: file)
            guard await session.claim(id) else { return .alreadyThere(id) }
            let metadata = await MetadataLoader.loadMetadata(from: file)
            try Task.checkCancellation()
            guard try await vault.addSong(id, fileAt: file, metadata: metadata, artwork: session.artwork) != nil else { return .failed }
            return .added(id)
        } catch {
            if !(error is CancellationError) {
                Log.scan.error("Couldn't import \(file.lastPathComponent): \(error.localizedDescription)")
            }
            return .failed
        }
    }

    // MARK: - Playlists

    /// - Parameter songs: the songs by the paths of their files.
    private func importPlaylists(in folder: URL, songs: [String: EntityID], _ summary: inout Summary) async throws {
        let sources = try await vault.importedPlaylists()
        for file in await MetadataLoader.scanPlaylists(in: folder) {
            let source = Self.path(of: file.fileURL, in: folder)
            guard !sources.contains(source), let id = EntityID.random(kind: Playlist.kind) else { continue }
            let tracks = file.trackURLs.compactMap { songs[$0.standardized.path] }
            // A file from elsewhere, none of whose songs are here.
            if tracks.isEmpty, !file.trackURLs.isEmpty { continue }
            var playlist = Playlist(id: id, name: file.name)
            playlist.add(playlist.newEntries(for: tracks))
            try await vault.create(playlist, source: source)
            summary.playlists += 1
            summary.missingInPlaylists += file.trackURLs.count - tracks.count
        }
    }

    /// The path of `file` inside `folder`.
    static func path(of file: URL, in folder: URL) -> String {
        let path = file.standardized.path, base = folder.standardized.path + "/"
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }
}
