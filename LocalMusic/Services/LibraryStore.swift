import Foundation
import Observation
import SyncKit
import SyncKitUI

/// Central store for the user's music library. Shows what `MusicVault` holds:
/// owns the slim `Track` array, an ID → Track lookup, debounced/filtered
/// display state and the playlists, and imports songs from a folder.
///
/// An edit shows at once and is saved right after, in order.
@Observable
@MainActor
final class LibraryStore {

    enum SortOption: String, CaseIterable, Identifiable, Sendable {
        case title, artist, album, duration

        var id: String { rawValue }

        var label: String {
            switch self {
            case .title:    return "Title"
            case .artist:   return "Artist"
            case .album:    return "Album"
            case .duration: return "Duration"
            }
        }

        var icon: String {
            switch self {
            case .title:    return "textformat"
            case .artist:   return "person"
            case .album:    return "square.stack"
            case .duration: return "clock"
            }
        }
    }

    enum Status {
        case opening
        case ready
        /// The library can't be opened.
        case failed(any Error)

        var isReady: Bool { if case .ready = self { true } else { false } }
    }

    // MARK: - Observed State

    private(set) var status: Status = .opening
    private(set) var tracks: [Track] = []
    private(set) var displayTracks: [Track] = []
    private(set) var sections: [LibrarySection] = []
    private(set) var playlists: [Playlist] = []
    /// Reads artwork, once the library is open.
    private(set) var artwork: ArtworkCache?
    /// Goes up when files may have arrived, so that views try again.
    private(set) var revision = 0
    /// The audio and artwork that isn't on this device.
    private(set) var blobsElsewhere: Set<BlobReference> = []
    private(set) var isFiltering: Bool = false
    /// The folder that songs were last imported from.
    private(set) var musicFolder: URL?
    private(set) var isImporting = false
    private(set) var importProgress: FolderImporter.Progress?
    private(set) var importSummary: FolderImporter.Summary?
    /// Something that failed and that the person should know about.
    var errorMessage: String?

    var isEmpty: Bool { tracks.isEmpty && playlists.isEmpty }

    var searchText: String = "" {
        didSet { scheduleApply() }
    }

    var sortOption: SortOption = .title {
        didSet {
            UserDefaults.standard.set(sortOption.rawValue, forKey: Self.sortDefaultsKey)
            scheduleApply(immediate: true)
        }
    }

    // MARK: - Internal Indexes

    @ObservationIgnored private(set) var vault: MusicVault?
    @ObservationIgnored private var isOpening = false
    /// Called after an edit was saved, to sync it.
    @ObservationIgnored var onEdit: (@MainActor () -> Void)?
    /// What to tell the person about an error. It names the place where the
    /// library syncs.
    @ObservationIgnored var describe: @MainActor (any Error) -> String = { SyncText.localMusic.text(for: $0) }
    @ObservationIgnored private var tracksByID: [EntityID: Track] = [:]
    @ObservationIgnored private var searchKeys: [String] = []
    @ObservationIgnored private var applyTask: Task<Void, Never>?
    @ObservationIgnored private var editTask: Task<Void, Never>?
    @ObservationIgnored private var stopImport: (() -> Void)?
    @ObservationIgnored private let folderBookmark: FolderBookmark

    private static let sortDefaultsKey = "librarySort"

    // MARK: - Init

    init(folderBookmark: FolderBookmark = .music) {
        self.folderBookmark = folderBookmark
        if let raw = UserDefaults.standard.string(forKey: Self.sortDefaultsKey),
           let opt = SortOption(rawValue: raw) {
            self.sortOption = opt
        }
        self.musicFolder = folderBookmark.load()
    }

    // MARK: - Lookup

    func track(_ id: EntityID) -> Track? { tracksByID[id] }

    func playlist(_ id: EntityID) -> Playlist? { playlists.first { $0.id == id } }

    /// What a song or playlist is called, or `nil` when it isn't there.
    func name(of id: EntityID) -> String? { track(id)?.title ?? playlist(id)?.name }

    func isOnDevice(_ track: Track) -> Bool { !blobsElsewhere.contains(track.audio) }

    func lyrics(for track: Track) async -> TrackLyrics? {
        do { return try await vault?.lyrics(of: track.id) } catch {
            Log.library.error("Couldn't read lyrics: \(error)")
            return nil
        }
    }

    /// Synchronous filter that reuses the pre-lowercased search index built
    /// during ingest. Avoids the per-track `.lowercased()` allocations the
    /// naive `tracks.filter { ... }` would incur — useful for sheets that
    /// need their own filtered view without going through the debounced
    /// `displayTracks` pipeline.
    func searchTracks(query: String, limit: Int? = nil) -> [Track] {
        let q = query.lowercased()
        if q.isEmpty {
            if let limit { return Array(tracks.prefix(limit)) }
            return tracks
        }
        var result: [Track] = []
        result.reserveCapacity(min(tracks.count, limit ?? .max))
        for i in 0..<tracks.count {
            if i < searchKeys.count, searchKeys[i].contains(q) {
                result.append(tracks[i])
                if let limit, result.count >= limit { break }
            }
        }
        return result
    }

    // MARK: - Opening

    /// Opens the library, off the main thread. When that fails, `status` says
    /// so, and calling this again tries again.
    ///
    /// - Returns: whether this call opened it. Two engines on one folder would
    ///   get in each other's way, so a call does nothing while another one is
    ///   opening it, or once it's open.
    @discardableResult
    func open(_ makeVault: @escaping @Sendable () throws -> MusicVault) async -> Bool {
        guard vault == nil, !isOpening else { return false }
        isOpening = true
        defer { isOpening = false }
        status = .opening
        do {
            let vault = try await Task.detached(priority: .userInitiated) { try makeVault() }.value
            self.vault = vault
            artwork = ArtworkCache(engine: vault.engine)
            try await reload()
            status = .ready
            Log.library.info("Opened the library: \(tracks.count) songs, \(playlists.count) playlists")
            return true
        } catch {
            vault = nil
            Log.library.error("Couldn't open the library: \(error)")
            status = .failed(error)
            return false
        }
    }

    /// Reads everything again.
    func reload() async throws {
        guard let vault else { return }
        await editTask?.value
        let tracks = try await vault.tracks()
        playlists = Self.sorted(try await vault.playlists())
        ingest(tracks: tracks)
        await refreshBlobs()
    }

    /// Reads what another device changed.
    func apply(_ changed: Set<EntityID>) async throws {
        guard let vault, !changed.isEmpty else { return }
        await editTask?.value
        var newTracks: [EntityID: Track?] = [:], newPlaylists: [EntityID: Playlist?] = [:]
        for id in changed {
            switch id.kind {
            case Track.kind: newTracks[id] = .some(try await vault.track(id))
            case Playlist.kind: newPlaylists[id] = .some(try await vault.playlist(id))
            // From a newer version of the app.
            default: break
            }
        }
        if !newPlaylists.isEmpty {
            playlists = Self.sorted(playlists.filter { newPlaylists[$0.id] == nil } + newPlaylists.values.compactMap { $0 })
        }
        if !newTracks.isEmpty {
            ingest(tracks: tracks.filter { newTracks[$0.id] == nil } + newTracks.values.compactMap { $0 })
        }
        await refreshBlobs()
    }

    /// Looks up again which files are on this device.
    func refreshBlobs() async {
        guard let vault, let elsewhere = try? await vault.engine.blobsElsewhere() else { return }
        blobsElsewhere = Set(elsewhere)
        revision += 1
    }

    // MARK: - Editing

    /// Saves an edit after those before it. When it fails, the library shows
    /// again what is saved.
    private func save(_ edit: @escaping @Sendable (MusicVault) async throws -> Void) {
        guard let vault else { return }
        let previous = editTask
        editTask = Task { [weak self] in
            await previous?.value
            do {
                try await edit(vault)
                self?.onEdit?()
            } catch {
                Log.library.error("Couldn't save an edit: \(error)")
                self?.show(error)
                Task { try? await self?.reload() }
            }
        }
    }

    /// Changes a playlist here. The caller saves the change.
    private func change(_ id: EntityID, _ change: (inout Playlist) -> Void) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        change(&playlists[index])
    }

    func deleteSongs(_ ids: Set<EntityID>) {
        for playlist in playlists where playlist.entries.contains(where: { ids.contains($0.track) }) {
            change(playlist.id) { $0.remove(Set($0.entries.filter { ids.contains($0.track) }.map(\.id))) }
        }
        ingest(tracks: tracks.filter { !ids.contains($0.id) })
        save { try await $0.deleteSongs(ids) }
    }

    /// `nil` when the name is empty or the library isn't open.
    @discardableResult
    func createPlaylist(name: String) -> Playlist? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, vault != nil, let id = EntityID.random(kind: Playlist.kind) else { return nil }
        let playlist = Playlist(id: id, name: name)
        playlists = Self.sorted(playlists + [playlist])
        save { try await $0.create(playlist) }
        return playlist
    }

    func deletePlaylists(at offsets: IndexSet) {
        deletePlaylists(Set(offsets.map { playlists[$0].id }))
    }

    func deletePlaylists(_ ids: Set<EntityID>) {
        playlists.removeAll { ids.contains($0.id) }
        save { vault in for id in ids { try await vault.deletePlaylist(id) } }
    }

    /// Adds songs at the end of a playlist.
    func add(_ tracks: [EntityID], to id: EntityID) {
        guard !tracks.isEmpty, let entries = playlist(id)?.newEntries(for: tracks) else { return }
        change(id) { $0.add(entries) }
        save { try await $0.add(entries, to: id) }
    }

    func removeEntries(_ entries: Set<String>, from id: EntityID) {
        guard !entries.isEmpty else { return }
        change(id) { $0.remove(entries) }
        save { try await $0.remove(entries, from: id) }
    }

    func moveEntries(from offsets: IndexSet, to destination: Int, in id: EntityID) {
        guard let positions = playlist(id)?.positions(moving: offsets, to: destination), !positions.isEmpty else { return }
        change(id) { $0.setPositions(positions) }
        save { try await $0.setPositions(positions, in: id) }
    }

    private static func sorted(_ playlists: [Playlist]) -> [Playlist] {
        playlists.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    // MARK: - Importing

    /// Remembers the folder and imports its songs and playlists. Call it in
    /// the picker's callback.
    func importSongs(from pickedFolder: URL) {
        folderBookmark.save(pickedFolder)
        musicFolder = folderBookmark.load()
        Task { await importAgain() }
    }

    /// Imports what's new in the folder that was picked last.
    func importAgain() async {
        guard let folder = musicFolder, !isImporting else { return }
        importSummary = nil
        let isAccessing = folder.startAccessingSecurityScopedResource()
        defer { if isAccessing { folder.stopAccessingSecurityScopedResource() } }
        importSummary = await runImport { try await $0.run(folder, onProgress: $1) }
    }

    /// Imports these files. Unlike the import of a folder, it leaves no
    /// summary, because nobody asked for it just now.
    ///
    /// - Returns: the paths of the files whose songs are in the library now.
    ///   `nil` when nothing could be imported, as during another import.
    func importSongs(_ files: [URL]) async -> Set<String>? {
        await runImport { Set(try await $0.importSongs(files, onProgress: $1).songs.keys) }
    }

    private typealias OnProgress = @Sendable (FolderImporter.Progress) -> Void

    /// Runs one import at a time, and shows how far it is and what it added.
    private func runImport<Result: Sendable>(
        _ run: @escaping @Sendable (FolderImporter, @escaping OnProgress) async throws -> Result
    ) async -> Result? {
        guard let vault, !isImporting else { return nil }
        isImporting = true
        importProgress = nil
        defer {
            isImporting = false
            importProgress = nil
            stopImport = nil
        }
        let task = Task {
            try await run(FolderImporter(vault: vault)) { progress in
                Task { @MainActor in
                    if self.isImporting { self.importProgress = progress }
                }
            }
        }
        stopImport = { task.cancel() }
        var result: Result?
        do {
            result = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch FolderImporter.Failure.inaccessible {
            errorMessage = "The folder can't be opened. Choose it again."
        } catch is CancellationError {
            Log.library.info("Import cancelled")
        } catch {
            show(error)
        }
        // Also what a stopped import added.
        do { try await reload() } catch { show(error) }
        onEdit?()
        return result
    }

    /// Tells the person about an error.
    func show(_ error: any Error) { errorMessage = describe(error) }

    func cancelImport() { stopImport?() }

    // MARK: - Indexing

    private func ingest(tracks: [Track]) {
        var byID: [EntityID: Track] = [:]
        var keys: [String] = []
        byID.reserveCapacity(tracks.count)
        keys.reserveCapacity(tracks.count)
        for t in tracks {
            byID[t.id] = t
            keys.append((t.title + " " + t.artist + " " + t.album).lowercased())
        }
        self.tracks = tracks
        self.tracksByID = byID
        self.searchKeys = keys
        scheduleApply(immediate: true)
    }

    private func scheduleApply(immediate: Bool = false) {
        applyTask?.cancel()
        let captureSearch = searchText
        let captureSort = sortOption
        let tracks = self.tracks
        let keys = self.searchKeys
        isFiltering = !immediate && !captureSearch.isEmpty
        applyTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { return }
            }
            guard let output = await Self.filterSortSection(
                tracks: tracks,
                keys: keys,
                query: captureSearch,
                sort: captureSort
            ), !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.displayTracks = output.0
                self.sections = output.1
                self.isFiltering = false
            }
        }
    }

    #if DEBUG
    /// Test-only: replaces the in-memory library and waits for the display
    /// pipeline to settle. Skips disk I/O so tests stay fast and isolated.
    func _testSeedTracks(_ tracks: [Track]) async {
        ingest(tracks: tracks)
        await applyTask?.value
    }

    /// Test-only: awaits the most recent filter/sort/section task. Useful
    /// after mutating `searchText` or `sortOption` to assert on
    /// `displayTracks` / `sections` without sleeping.
    func _testWaitForApply() async {
        await applyTask?.value
    }

    /// Test-only: waits until every edit so far is saved.
    func _testWaitForEdits() async {
        await editTask?.value
    }
    #endif

    /// Filters, sorts, and pre-computes sections in a single detached task so
    /// large libraries don't block the main thread.
    ///
    /// `Task.checkCancellation` is consulted between each phase and every
    /// 1024 sort comparisons. The outer `withTaskCancellationHandler`
    /// forwards the parent task's cancellation into the detached worker —
    /// without it, cancelling `applyTask` would only abandon the await and
    /// leave the worker running to completion.
    private static func filterSortSection(tracks: [Track],
                                          keys: [String],
                                          query: String,
                                          sort: SortOption) async -> ([Track], [LibrarySection])? {
        let task = Task.detached(priority: .userInitiated) { () throws -> ([Track], [LibrarySection]) in
            var indices: [Int]
            let q = query.lowercased()
            if q.isEmpty {
                indices = Array(tracks.indices)
            } else {
                indices = []
                indices.reserveCapacity(tracks.count)
                for i in 0..<tracks.count {
                    if i % 1024 == 0 { try Task.checkCancellation() }
                    if i < keys.count, keys[i].contains(q) { indices.append(i) }
                }
            }
            try Task.checkCancellation()
            var comparisons = 0
            try indices.sort { l, r in
                comparisons += 1
                if comparisons % 1024 == 0 {
                    try Task.checkCancellation()
                }
                let a = tracks[l]
                let b = tracks[r]
                switch sort {
                case .title:
                    return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                case .artist:
                    let cmp = a.artist.localizedCaseInsensitiveCompare(b.artist)
                    if cmp != .orderedSame { return cmp == .orderedAscending }
                    return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                case .album:
                    let cmp = a.album.localizedCaseInsensitiveCompare(b.album)
                    if cmp != .orderedSame { return cmp == .orderedAscending }
                    return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
                case .duration:
                    return a.duration < b.duration
                }
            }
            try Task.checkCancellation()
            let result = indices.map { tracks[$0] }
            let sections = makeSections(result, sort: sort)
            return (result, sections)
        }
        return await withTaskCancellationHandler {
            try? await task.value
        } onCancel: {
            task.cancel()
        }
    }
}

// MARK: - Sectioning

struct LibrarySection: Identifiable, Equatable, Sendable {
    var id: String { title }
    let title: String
    let tracks: [Track]
}

extension LibraryStore {
    fileprivate nonisolated static func makeSections(_ tracks: [Track],
                                                     sort: SortOption) -> [LibrarySection] {
        guard !tracks.isEmpty else { return [] }
        switch sort {
        case .title:    return bucketByFirstLetter(tracks, key: \.title)
        case .artist:   return bucketByFirstLetter(tracks, key: \.artist)
        case .album:    return bucketByFirstLetter(tracks, key: \.album)
        case .duration: return bucketByDuration(tracks)
        }
    }

    nonisolated private static func bucketByFirstLetter(_ tracks: [Track],
                                                       key: KeyPath<Track, String>) -> [LibrarySection] {
        var sections: [LibrarySection] = []
        var currentTitle: String?
        var currentTracks: [Track] = []
        for t in tracks {
            let letter = sectionLetter(for: t[keyPath: key])
            if letter != currentTitle {
                if let ct = currentTitle, !currentTracks.isEmpty {
                    sections.append(LibrarySection(title: ct, tracks: currentTracks))
                }
                currentTitle = letter
                currentTracks = []
            }
            currentTracks.append(t)
        }
        if let ct = currentTitle, !currentTracks.isEmpty {
            sections.append(LibrarySection(title: ct, tracks: currentTracks))
        }
        return sections
    }

    nonisolated private static func sectionLetter(for value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "#" }
        if first.isLetter {
            return String(first).uppercased()
        }
        return "#"
    }

    nonisolated private static func bucketByDuration(_ tracks: [Track]) -> [LibrarySection] {
        let buckets: [(String, ClosedRange<Double>)] = [
            ("Under 1 min", 0...59.999),
            ("1\u{2013}3 min",     60...179.999),
            ("3\u{2013}5 min",     180...299.999),
            ("5\u{2013}10 min",    300...599.999),
            ("10+ min",     600...Double.greatestFiniteMagnitude)
        ]
        var grouped: [String: [Track]] = [:]
        var order: [String] = []
        for (name, _) in buckets { order.append(name); grouped[name] = [] }
        for t in tracks {
            for (name, range) in buckets where range.contains(t.duration) {
                grouped[name, default: []].append(t)
                break
            }
        }
        return order.compactMap { name in
            let entries = grouped[name] ?? []
            return entries.isEmpty ? nil : LibrarySection(title: name, tracks: entries)
        }
    }
}
