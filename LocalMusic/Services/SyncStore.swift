import Foundation
import Observation
import SyncKit
import SyncKitUI

/// Connects the library to SyncKit's sync and its shared screens. Until the
/// person turns sync on, the library is only on this device.
@Observable
@MainActor
final class SyncStore {
    /// Runs sync, and holds what the shared screens show. `nil` until the
    /// library is open.
    private(set) var model: SyncModel?

    /// Whether every song is kept on this device. Otherwise songs are
    /// downloaded when they're played.
    var keepsAllSongs: Bool {
        didSet {
            defaults.set(!keepsAllSongs, forKey: Self.streamsKey)
            model?.requestSync()
        }
    }

    private static let streamsKey = "downloadsSongsOnlyWhenPlayed"

    /// Where the engine's objects go.
    @ObservationIgnored let place: SyncPlace
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var library: LibraryStore?

    init(place: SyncPlace = .ofThisBuild(), defaults: UserDefaults = .standard) {
        self.place = place
        self.defaults = defaults
        keepsAllSongs = !defaults.bool(forKey: Self.streamsKey)
    }

    /// Whether this device is in a synced library.
    var isOn: Bool { model?.isOn ?? false }
    /// Whether this device just joined, and can't change anything yet.
    var isGettingLibrary: Bool { model?.isGettingLibrary ?? false }
    var isSyncing: Bool { model?.isSyncing ?? false }
    /// The first line of Settings › Sync, such as `Up to date`. `nil` while
    /// sync is off.
    var headline: SyncHeadline? { model?.headline }
    /// How many things in Settings › Sync need the person.
    var questions: Int { model?.badge ?? 0 }

    /// Call once the library is open.
    func start(_ library: LibraryStore) async {
        guard let vault = library.vault else { return }
        self.library = library
        let service = MusicSync(vault: vault, library: library, place: place) { [weak self] in self?.keepsAllSongs ?? true }
        let model = SyncModel(app: .localMusic, service: service, defaults: defaults)
        self.model = model
        library.onEdit = { [weak model] in model?.requestSync() }
        await model.start()
    }

    /// Syncs now and then while the app is open.
    func setActive(_ isActive: Bool) { model?.setActive(isActive) }

    func sync() async { await model?.sync() }

    /// Frees the space of songs on this device. Those that haven't safely
    /// synced yet stay.
    ///
    /// - Returns: how many are gone from this device.
    @discardableResult
    func removeDownloads(of tracks: [Track]) async -> Int {
        guard let engine = library?.vault?.engine else { return 0 }
        var removed = 0
        for track in tracks where engine.isOnDevice(track.audio) {
            do { if try await engine.evict(track.audio) { removed += 1 } } catch {
                Log.sync.warning("Couldn't remove a download: \(error)")
            }
        }
        await library?.refreshBlobs()
        await model?.measureStorage()
        return removed
    }
}
