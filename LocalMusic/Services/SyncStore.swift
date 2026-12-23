import Foundation
import Observation
import SyncKit

/// Runs sync and holds what Settings shows about it. Until the person turns
/// sync on, the library is only on this device.
@Observable
@MainActor
final class SyncStore {
    private(set) var phase: SyncEngine.Phase = .off
    private(set) var devices: [SyncDevice] = []
    private(set) var warnings: [SyncWarning] = []
    private(set) var lastSynced: Date?
    private(set) var isSyncing = false
    /// Why the last sync failed.
    private(set) var problem: String?
    /// Where the library syncs. iCloud, unless this build can't use it or the
    /// person picked a folder.
    private(set) var place: SyncPlace
    /// The folder the person picked, if it can still be found.
    private(set) var folder: URL?
    /// What to ask about iCloud before anything syncs again.
    private var cloudWarning: SyncWarning?
    private(set) var uploadsLeft = 0
    private(set) var downloadsLeft = 0

    /// Whether every song is kept on this device. Otherwise songs are
    /// downloaded when they're played.
    var keepsAllSongs: Bool {
        didSet {
            defaults.set(!keepsAllSongs, forKey: Key.streams)
            requestSync()
        }
    }

    private enum Key {
        static let place = "syncPlace"
        static let streams = "downloadsSongsOnlyWhenPlayed"
        static let recoveryCodeChanged = "recoveryCodeChanged"
        static let troubleSince = "syncTroubleSince"
        static let returned = "returnedEntities"
    }

    /// How long to wait after an edit, for the next one.
    private static let pause: Duration = .seconds(2)
    /// How often to look for what other devices wrote, while the app is open.
    private static let interval: Duration = .seconds(60)

    /// Where the engine's objects go. The engine is made with it before the
    /// person has chosen a place.
    @ObservationIgnored let store = SyncPlaceStore()
    @ObservationIgnored private let cloud: (any CloudStore)?
    @ObservationIgnored private let access: any FolderAccess
    @ObservationIgnored private let bookmark: FolderBookmark
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var library: LibraryStore?
    @ObservationIgnored private var report = SyncReport()
    /// Whether someone asked for a sync while one was running.
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var requestTask: Task<Void, Never>?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var transferTask: Task<Void, Never>?

    var engine: SyncEngine? { library?.vault?.engine }

    /// - Parameter cloud: `nil` when this build can't use iCloud.
    init(cloud: (any CloudStore)? = CloudAccess.store(), access: any FolderAccess = CoordinatedFolderAccess(),
         bookmark: FolderBookmark = .sync, defaults: UserDefaults = .standard) {
        self.cloud = cloud
        self.access = access
        self.bookmark = bookmark
        self.defaults = defaults
        keepsAllSongs = !defaults.bool(forKey: Key.streams)
        let picked = bookmark.load()
        // Someone who synced through a folder before there was a choice stays
        // with it.
        place = defaults.string(forKey: Key.place).flatMap(SyncPlace.init) ?? (picked == nil && cloud != nil ? .iCloud : .folder)
        useFolder(picked)
        store.whenCloudChanges { [weak self] warning in
            Task { @MainActor in self?.ask(warning) }
        }
    }

    // MARK: - Starting

    /// Call once the library is open.
    func start(_ library: LibraryStore) async {
        self.library = library
        library.onEdit = { [weak self] in
            // It may have deleted something that a warning is about.
            self?.updateWarnings()
            self?.requestSync()
        }
        // The library has just been read, with whatever arrived before the
        // app was stopped.
        if let engine, let report = try? await engine.unhandledChanges() { await finish(report) }
        await refresh()
    }

    /// Syncs now and then while the app is open.
    func setActive(_ isActive: Bool) {
        timerTask?.cancel()
        guard isActive else { return }
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.sync()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    // MARK: - The place

    /// Whether this build can use iCloud.
    var hasCloud: Bool { cloud != nil }

    /// Whether there is a place to sync through.
    var isPlaceReady: Bool {
        switch place {
        case .iCloud: hasCloud
        case .folder: folder != nil
        }
    }

    /// The library stays in the place it was started in.
    var canChangePlace: Bool { phase == .off || phase == .removed }

    func choose(_ place: SyncPlace) {
        guard canChangePlace, place != self.place else { return }
        setPlace(place)
        problem = nil
    }

    private func setPlace(_ place: SyncPlace) {
        self.place = place
        defaults.set(place.rawValue, forKey: Key.place)
        cloudWarning = nil
        useStore()
        updateWarnings()
    }

    private func useStore() {
        switch place {
        case .iCloud: store.use(cloud)
        case .folder: store.use(folder, access: access)
        }
    }

    private func ask(_ warning: SyncWarning?) {
        guard cloudWarning != warning, place == .iCloud else { return }
        cloudWarning = warning
        updateWarnings()
    }

    /// Puts the library back into iCloud after its data was deleted there, or
    /// into the account that's signed in now. The person asked for it.
    func startAgainInCloud() async throws {
        try await cloud?.startAgain()
        ask(nil)
        problem = nil
        await sync()
    }

    /// Call it in the picker's callback.
    func pickFolder(_ url: URL) {
        guard bookmark.save(url) else {
            problem = "The folder can't be used. Choose another one."
            return
        }
        useFolder(bookmark.load())
        setPlace(.folder)
        problem = nil
        requestSync()
    }

    private func useFolder(_ url: URL?) {
        if folder != url { folder?.stopAccessingSecurityScopedResource() }
        // Kept open for as long as the app runs.
        _ = url?.startAccessingSecurityScopedResource()
        folder = url
        useStore()
    }

    // MARK: - Syncing

    /// Syncs shortly, together with what else changes meanwhile.
    func requestSync() {
        requestTask?.cancel()
        requestTask = Task { [weak self] in
            try? await Task.sleep(for: Self.pause)
            if !Task.isCancelled { await self?.sync() }
        }
    }

    func sync() async {
        guard let engine else { return }
        await refresh()
        guard phase == .on || phase == .catchingUp else { return }
        guard isPlaceReady else {
            if place == .iCloud { problem = SyncMessage.noCloud }
            return
        }
        guard !isSyncing else {
            // The one that's running may be past what this one is about.
            isWanted = true
            return
        }
        isSyncing = true
        isWanted = false
        do {
            await finish(try await engine.sync())
            problem = nil
            // The old account may be back.
            ask(nil)
        } catch {
            Log.sync.error("Sync failed: \(error)")
            if !(error is CancellationError) { problem = SyncMessage.text(for: error) }
            // Some of it may have been done.
            if let partial = try? await engine.unhandledChanges() { await apply(partial) }
        }
        isSyncing = false
        await refresh()
        transfer()
        if isWanted { requestSync() }
    }

    /// Shows what a sync brought.
    func finish(_ report: SyncReport) async {
        self.report = report
        let since = SyncWarning.updated(defaults.dictionary(forKey: Key.troubleSince) as? [String: Date] ?? [:], with: report, now: Date())
        defaults.set(since, forKey: Key.troubleSince)
        await apply(report)
    }

    private func apply(_ report: SyncReport) async {
        // `handled` forgets it, but the person may not have seen it yet.
        if report.recoveryCodeChanged { defaults.set(true, forKey: Key.recoveryCodeChanged) }
        do {
            try await library?.apply(report.changed)
            try await noteReturned(report.revived)
            try await engine?.handled(report)
        } catch {
            // They come again with the next report.
            Log.sync.error("Couldn't show what changed: \(error)")
        }
        updateWarnings()
    }

    /// Remembers what came back, because `handled` forgets it and the person
    /// may not have seen it yet.
    private func noteReturned(_ revived: Set<EntityID>) async throws {
        guard let engine, let library else { return }
        var returned = self.returned
        for id in revived {
            if let revival = try await engine.revival(of: id) { returned[id.description] = revival.editedOn }
        }
        // What was deleted again needs no warning any more.
        self.returned = returned.filter { EntityID($0.key).flatMap { library.name(of: $0) } != nil }
    }

    /// The device that changed each song or playlist that came back, by its
    /// ID, until the person has seen it.
    private var returned: [String: String] {
        get { defaults.dictionary(forKey: Key.returned) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Key.returned) }
    }

    func dismissReturned(_ ids: [EntityID]) {
        returned = returned.filter { id, _ in !ids.contains { $0.description == id } }
        updateWarnings()
    }

    func deleteReturned(_ ids: [EntityID]) {
        let songs = ids.filter { $0.kind == Track.kind }, playlists = ids.filter { $0.kind == Playlist.kind }
        if !songs.isEmpty { library?.deleteSongs(Set(songs)) }
        if !playlists.isEmpty { library?.deletePlaylists(Set(playlists)) }
        dismissReturned(ids)
    }

    private func updateWarnings() {
        let items = returned.compactMap { text, device -> SyncWarning.Returned? in
            guard let id = EntityID(text), let name = library?.name(of: id) else { return nil }
            return SyncWarning.Returned(id: id, name: name, device: device)
        }
        warnings = (cloudWarning.map { [$0] } ?? []) + SyncWarning.all(
            in: report,
            recoveryCodeChanged: defaults.bool(forKey: Key.recoveryCodeChanged),
            since: defaults.dictionary(forKey: Key.troubleSince) as? [String: Date] ?? [:],
            now: Date()
        ) + SyncWarning.ofReturned(items)
    }

    func dismissRecoveryCodeWarning() {
        defaults.removeObject(forKey: Key.recoveryCodeChanged)
        updateWarnings()
    }

    /// Reads the engine's state again.
    func refresh() async {
        guard let engine else { return }
        phase = await engine.phase
        if phase == .off {
            // Another build may have chosen iCloud.
            if place == .iCloud, !hasCloud { setPlace(.folder) }
        } else {
            // From now on it stays, whatever a later build would choose.
            defaults.set(place.rawValue, forKey: Key.place)
        }
        devices = await engine.devices()
        lastSynced = await engine.lastSynced
    }

    /// The name of a device, also of one that was removed.
    func name(of device: String) async -> String {
        await engine?.writer(device)?.name ?? "Unknown device"
    }

    // MARK: - Songs and artwork

    /// Sends and fetches files. An edit doesn't wait for them.
    private func transfer() {
        guard transferTask == nil, phase == .on, let engine else { return }
        transferTask = Task { [weak self] in
            await self?.upload(with: engine)
            await self?.download(with: engine)
            await self?.library?.refreshBlobs()
            self?.transferTask = nil
        }
    }

    private func upload(with engine: SyncEngine) async {
        uploadsLeft = (try? await engine.blobsToUpload().count) ?? 0
        guard uploadsLeft > 0 else { return }
        let progress = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if let left = try? await engine.blobsToUpload().count, !Task.isCancelled { self?.uploadsLeft = left }
            }
        }
        defer { progress.cancel() }
        do { try await engine.uploadBlobs() } catch {
            Log.sync.error("Upload failed: \(error)")
            problem = SyncMessage.text(for: error)
        }
        uploadsLeft = (try? await engine.blobsToUpload().count) ?? 0
    }

    private func download(with engine: SyncEngine) async {
        guard var wanted = try? await engine.blobsElsewhere() else { return }
        // Artwork is small, and lists show it all the time.
        if !keepsAllSongs {
            let artwork = Set(library?.tracks.compactMap(\.artwork) ?? [])
            wanted.removeAll { !artwork.contains($0) }
        }
        downloadsLeft = wanted.count
        defer { downloadsLeft = 0 }
        for (index, blob) in wanted.enumerated() {
            do { try await engine.download(blob) } catch ObjectStoreError.unavailable(let reason) {
                Log.sync.warning("Downloads stopped: \(reason)")
                return
            } catch {
                // The device that has it may still be uploading it.
                Log.sync.debug("Not downloaded: \(error)")
            }
            downloadsLeft = wanted.count - index - 1
            if index % 20 == 19 { await library?.refreshBlobs() }
        }
    }

    /// Frees the space of songs on this device. Those that haven't safely
    /// synced yet stay.
    ///
    /// - Returns: how many are gone from this device.
    @discardableResult
    func removeDownloads(of tracks: [Track]) async -> Int {
        guard let engine else { return 0 }
        var removed = 0
        for track in tracks where engine.isOnDevice(track.audio) {
            do { if try await engine.evict(track.audio) { removed += 1 } } catch {
                Log.sync.warning("Couldn't remove a download: \(error)")
            }
        }
        await library?.refreshBlobs()
        return removed
    }

    // MARK: - Changes to the vault

    /// Runs something that may replace what's on this device, such as joining,
    /// then shows the library again.
    func afterChangingVault() async throws {
        report = SyncReport()
        await refresh()
        try await library?.reload()
        await sync()
    }

    func remove(_ device: String) async throws {
        guard let engine else { return }
        do { await finish(try await engine.remove(device)) } catch {
            // It may have been removed all the same.
            await sync()
            throw error
        }
        await refresh()
    }

    func trust(_ device: String) async throws {
        try await engine?.trust(device)
        await sync()
    }

    func giveUpOtherSides() async throws {
        try await engine?.giveUpOtherSides()
        await sync()
    }
}
