import Observation
import SyncKit

/// The stores, and what the parts of a window share: the page it shows, and
/// what the person is asked. A Mac has one, and an iPad one for each window.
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
    /// The tab of the Mac app's settings.
    var settingsTab = SettingsTab.sync
    #if os(iOS)
    enum Sheet: String, Identifiable {
        case settings, sync
        var id: Self { self }
    }

    /// What an iPad shows on top of the window.
    var sheet: Sheet?
    #endif

    /// The songs a new playlist starts with, while the person names it.
    var newPlaylistSongs: [EntityID]?
    /// The songs the person is asked about before they're deleted.
    var songsToDelete: [Track] = []
    var isPickingImport = false

    private(set) var downloading: Set<EntityID> = []
    /// Only the Mac app exports.
    var exportProgress: LibraryExporter.Progress?
    @ObservationIgnored var exportTask: Task<Void, Never>?

    init(player: AudioPlayerManager = AudioPlayerManager(), library: LibraryStore = LibraryStore(), sync: SyncStore = SyncStore()) {
        (self.player, self.library, self.sync) = (player, library, sync)
    }

    func createPlaylist(name: String) {
        if let playlist = library.createPlaylist(name: name) {
            library.add(newPlaylistSongs ?? [], to: playlist.id)
            page = .playlist(playlist.id)
        }
        newPlaylistSongs = nil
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
                library.errorMessage = "Some songs stay on \(WindowText.thisDevice) until they're safe in the sync folder and another device knows about them."
            }
        }
    }

    func cancelExport() { exportTask?.cancel() }
}
