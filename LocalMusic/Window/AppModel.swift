import Foundation
import Observation
import SyncKit
import SyncKitUI
#if os(macOS)
import AppKit
#endif

/// The stores, and what the parts of a window share: the page it shows, and
/// what the person is asked. A Mac has one, and an iPad one for each window.
@Observable
@MainActor
final class AppModel {
    enum Page: Hashable {
        case library
        case nowPlaying
        /// The list of playlists. With a sidebar, that has them.
        case playlists
        case playlist(EntityID)
    }

    /// A part of the settings. A Mac shows it as a tab of the settings'
    /// window, and other devices open it in a sheet.
    enum SettingsPart: String, Hashable, Identifiable {
        case all, sync, library, about
        var id: Self { self }
    }

    /// What to export, until the person has picked a folder for it.
    struct Export: Sendable {
        var tracks: [Track]
        var playlists: [Playlist] = []
    }

    let player: AudioPlayerManager
    let library: LibraryStore
    let sync: SyncStore
    let recognizer: SongRecognizer
    #if os(macOS)
    let purchases: PurchaseStore
    #endif

    var page: Page? = .library {
        didSet {
            switch page {
            case .playlist(let id): openPlaylist = id
            case .playlists: openPlaylist = nil
            case .library, .nowPlaying, nil: break
            }
        }
    }
    /// The playlist that the tab with the playlists comes back to.
    private(set) var openPlaylist: EntityID?

    /// The tab of a Mac's settings.
    var settingsTab = SettingsPart.sync
    /// The settings on top of the window, except on a Mac.
    var settingsSheet: SettingsPart?

    /// The songs a new playlist starts with, while the person names it.
    var newPlaylistSongs: [EntityID]?
    /// The songs the person is asked about before they're deleted.
    var songsToDelete: [Track] = []
    var isPickingImport = false
    /// Whether the sheet that recognizes songs is open.
    var isRecognizing = false
    var pendingExport: Export?
    /// Says where the exported songs are.
    var exportSummary: String?

    private(set) var downloading: Set<EntityID> = []
    private(set) var exportProgress: LibraryExporter.Progress?
    @ObservationIgnored private var exportTask: Task<Void, Never>?

    /// - Parameter listener: what stands in for the microphone and Shazam in
    ///   tests.
    #if os(macOS)
    init(player: AudioPlayerManager = AudioPlayerManager(), library: LibraryStore = LibraryStore(), sync: SyncStore = SyncStore(),
         purchases: PurchaseStore = PurchaseStore(), listener: SongListener = .shazam) {
        (self.player, self.library, self.sync, self.purchases) = (player, library, sync, purchases)
        recognizer = SongRecognizer(player: player, listener: listener)
    }
    #else
    init(player: AudioPlayerManager = AudioPlayerManager(), library: LibraryStore = LibraryStore(), sync: SyncStore = SyncStore(),
         listener: SongListener = .shazam) {
        (self.player, self.library, self.sync) = (player, library, sync)
        recognizer = SongRecognizer(player: player, listener: listener)
    }
    #endif

    func createPlaylist(name: String) {
        if let playlist = library.createPlaylist(name: name) {
            library.add(newPlaylistSongs ?? [], to: playlist.id)
            page = .playlist(playlist.id)
        }
        newPlaylistSongs = nil
    }

    /// Leaves a playlist that was deleted, here or on another device.
    func leaveDeletedPlaylist(for page: Page) {
        guard let id = openPlaylist, library.playlist(id) == nil else { return }
        openPlaylist = nil
        if self.page == .playlist(id) { self.page = page }
    }

    // MARK: - Songs

    func play(_ index: Int, of queue: [Track]) {
        guard let track = queue[safe: index] else { return }
        player.play(track: track, queue: queue, startIndex: index)
    }

    func download(_ tracks: [Track]) {
        guard let engine = library.vault?.engine else { return }
        let wanted = tracks.filter { !library.isOnDevice($0) && !downloading.contains($0.id) }
        guard !wanted.isEmpty else { return }
        downloading.formUnion(wanted.map(\.id))
        Task {
            var failure: (any Error)?
            for track in wanted {
                do { try await engine.download(track.audio) } catch { failure = error }
                downloading.remove(track.id)
                await library.refreshBlobs()
            }
            if let failure { library.errorMessage = SyncText.localMusic.text(for: failure) }
        }
    }

    func removeDownloads(of tracks: [Track]) {
        let here = tracks.filter(library.isOnDevice)
        Task {
            if await sync.removeDownloads(of: here) < here.count {
                library.errorMessage = "Some songs stay on \(Device.this) until they've synced and another device knows about them."
            }
        }
    }

    // MARK: - Exporting

    /// Writes the pending export to the folder, as ordinary audio files.
    func export(_ export: Export, to parent: URL) {
        guard let engine = library.vault?.engine, exportTask == nil else { return }
        exportProgress = LibraryExporter.Progress(completed: 0, total: export.tracks.count)
        exportTask = Task {
            let isAccessing = parent.startAccessingSecurityScopedResource()
            do {
                let exporter = LibraryExporter(engine: engine)
                let summary = try await exporter.run(export.tracks, playlists: export.playlists, into: parent) { progress in
                    Task { @MainActor in
                        if self.exportProgress != nil { self.exportProgress = progress }
                    }
                }
                if !summary.failed.isEmpty {
                    library.errorMessage = ExportText.failed(summary.failed)
                } else {
                    #if os(macOS)
                    NSWorkspace.shared.activateFileViewerSelecting([summary.folder])
                    #else
                    exportSummary = ExportText.summary(summary)
                    #endif
                }
            } catch is CancellationError {
                Log.library.info("Export cancelled")
            } catch {
                library.errorMessage = SyncText.localMusic.text(for: error)
            }
            if isAccessing { parent.stopAccessingSecurityScopedResource() }
            exportProgress = nil
            exportTask = nil
        }
    }

    func cancelExport() { exportTask?.cancel() }
}
