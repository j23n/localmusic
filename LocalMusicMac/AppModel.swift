import AppKit
import Observation
import SyncKit

/// The stores, and what the windows and the menus share.
@Observable
@MainActor
final class AppModel {
    enum Page: Hashable {
        case library
        case nowPlaying
        case playlist(EntityID)
    }

    enum SettingsTab: Hashable {
        case sync, library, about
    }

    let player: AudioPlayerManager
    let library: LibraryStore
    let sync: SyncStore

    var page: Page? = .library
    var settingsTab = SettingsTab.sync

    /// The songs a new playlist starts with, while the person names it.
    var newPlaylistSongs: [EntityID]?
    /// The songs the person is asked about before they're deleted.
    var songsToDelete: [Track] = []
    var isPickingImport = false

    private(set) var downloading: Set<EntityID> = []
    private(set) var exportProgress: LibraryExporter.Progress?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var spaceBar: Any?

    init(player: AudioPlayerManager = AudioPlayerManager(), library: LibraryStore = LibraryStore(), sync: SyncStore = SyncStore()) {
        (self.player, self.library, self.sync) = (player, library, sync)
    }

    // MARK: - Opening

    /// Tests run inside the app, and must not open the person's library.
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// - Parameter startingOver: delete this Mac's copy of the library first.
    ///   The person confirmed it.
    func open(startingOver: Bool = false) async {
        guard library.vault == nil, !Self.isTesting else { return }
        CrashDiagnosticsService.shared.setEnabled(UserDefaults.standard.bool(forKey: "crashReportingEnabled"))
        SharedSong.removeAll()
        playWithSpaceBar()
        let store = sync.store, name = Host.current().localizedName ?? "Mac"
        let isOpen = await library.open {
            let folder = try LibraryFolder.url()
            if startingOver { try LibraryFolder.remove() }
            return MusicVault(engine: try SyncEngine(
                app: MusicVault.app, folder: folder, store: store,
                secrets: KeychainSecretStore(), deviceName: name, deviceKind: "mac"
            ))
        }
        guard isOpen, let engine = library.vault?.engine else { return }
        player.use(engine, artwork: library.artwork)
        await sync.start(library)
        // Also in the background, because a Mac app keeps running there.
        sync.setActive(true)
    }

    /// The space bar plays and pauses, unless someone is typing or has moved
    /// the focus to a button.
    private func playWithSpaceBar() {
        guard spaceBar == nil else { return }
        spaceBar = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let isPlain = event.charactersIgnoringModifiers == " "
                && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            let isHandled = isPlain && MainActor.assumeIsolated {
                guard let self, self.player.currentTrack != nil, let window = event.window, window.attachedSheet == nil,
                      window.firstResponder === window || window.firstResponder is NSTableView else { return false }
                self.player.togglePlayPause()
                return true
            }
            return isHandled ? nil : event
        }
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
            if let failure { library.errorMessage = SyncMessage.text(for: failure) }
        }
    }

    func removeDownloads(of tracks: [Track]) {
        let here = tracks.filter(library.isOnDevice)
        Task {
            if await sync.removeDownloads(of: here) < here.count {
                library.errorMessage = "Some songs stay on this Mac until they're safe in the sync folder and another device knows about them."
            }
        }
    }

    func deleteSongs() {
        library.deleteSongs(Set(songsToDelete.map(\.id)))
        songsToDelete = []
    }

    // MARK: - Exporting

    /// Asks where to, then writes the songs as ordinary audio files.
    func exportCopies(of tracks: [Track]) {
        if tracks.count == 1, let track = tracks.first {
            exportCopy(of: track)
        } else if !tracks.isEmpty {
            export(tracks, playlists: [])
        }
    }

    func exportLibrary() { export(library.tracks, playlists: library.playlists) }

    func cancelExport() { exportTask?.cancel() }

    private func exportCopy(of track: Track) {
        guard let engine = library.vault?.engine else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = SharedSong.fileName(for: track)
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Task {
            let files = FileManager.default, copy = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? files.removeItem(at: copy) }
            do {
                try await LibraryExporter(engine: engine).write(track, to: copy)
                // The panel asked before replacing a file.
                if files.fileExists(atPath: file.path) { try files.removeItem(at: file) }
                try files.moveItem(at: copy, to: file)
            } catch {
                library.errorMessage = SyncMessage.text(for: error)
            }
        }
    }

    private func export(_ tracks: [Track], playlists: [Playlist]) {
        guard let engine = library.vault?.engine, exportTask == nil else { return }
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        panel.message = "Choose where to put the folder with the exported songs. They aren't encrypted there."
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        exportProgress = LibraryExporter.Progress(completed: 0, total: tracks.count)
        exportTask = Task {
            do {
                let summary = try await LibraryExporter(engine: engine).run(tracks, playlists: playlists, into: parent) { progress in
                    Task { @MainActor [weak self] in
                        if self?.exportProgress != nil { self?.exportProgress = progress }
                    }
                }
                if !summary.failed.isEmpty { library.errorMessage = ExportText.failed(summary.failed) }
                NSWorkspace.shared.activateFileViewerSelecting([summary.folder])
            } catch is CancellationError {
                Log.library.info("Export cancelled")
            } catch {
                library.errorMessage = SyncMessage.text(for: error)
            }
            exportProgress = nil
            exportTask = nil
        }
    }
}
