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

    /// Where the engine's objects go. The person chooses in SyncKit's screens.
    @ObservationIgnored let places: SyncPlaceStore
    @ObservationIgnored private let cloud: CloudKitObjectStore?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var library: LibraryStore?

    /// - Parameter cloud: the store in iCloud, if `places` has it.
    init(places: SyncPlaceStore, cloud: CloudKitObjectStore? = nil, defaults: UserDefaults = .standard) {
        (self.places, self.cloud, self.defaults) = (places, cloud, defaults)
        keepsAllSongs = !defaults.bool(forKey: Self.streamsKey)
    }

    /// With the places of this build.
    convenience init() {
        #if DEBUG
        if let folder = UITest.syncFolder {
            self.init(places: .localMusic(cloud: FolderObjectStore(folder: folder), deviceName: Device.name))
            return
        }
        #endif
        let cloud = CloudAccess.store()
        self.init(places: .localMusic(cloud: cloud, deviceName: Device.name), cloud: cloud)
    }

    /// Whether this device is in a synced library.
    var isOn: Bool { model?.isOn ?? false }
    /// Whether this device just joined, and can't change anything yet.
    var isGettingLibrary: Bool { model?.isGettingLibrary ?? false }
    var isSyncing: Bool { model?.isSyncing ?? false }
    /// How many things in Settings › Sync need the person.
    var questions: Int { model?.badge ?? 0 }

    /// Call once the library is open.
    func start(_ library: LibraryStore) async {
        guard let vault = library.vault else { return }
        self.library = library
        let service = MusicSync(vault: vault, library: library, places: places, cloud: cloud) { [weak self] in self?.keepsAllSongs ?? true }
        let model = SyncModel(app: .localMusic, service: service, defaults: defaults)
        self.model = model
        library.onEdit = { [weak model] in model?.requestSync() }
        library.describe = { [weak model] in (model?.text ?? .localMusic).text(for: $0) }
        await model.start()
    }

    /// Syncs now and then while the app is open.
    func setActive(_ isActive: Bool) { model?.setActive(isActive) }

    func sync() async { await model?.sync() }

    /// Frees the space of songs on this device. Those that haven't safely
    /// synced yet stay.
    ///
    /// - Returns: how many are gone from this device.
    /// - Throws: why none of them could go, such as no connection.
    func removeDownloads(of tracks: [Track]) async throws -> Int {
        guard let engine = library?.vault?.engine else { return 0 }
        var removed = 0, failure: (any Error)?
        for track in tracks where engine.isOnDevice(track.audio) {
            do { if try await engine.evict(track.audio) { removed += 1 } } catch {
                Log.sync.warning("Couldn't remove a download: \(error)")
                failure = error
            }
        }
        await library?.refreshBlobs()
        await model?.measureStorage()
        if removed == 0, let failure { throw failure }
        return removed
    }
}
