#if os(macOS)
import Foundation
import Observation

/// Copies songs bought in the iTunes Store into the library while the app is
/// open. The person picks the Music app's folder once, and it's only read.
///
/// Each purchase is copied once. So one that the person deletes from the
/// library stays deleted, and one whose tags change isn't copied again.
@Observable
@MainActor
final class PurchaseStore {
    /// Whether purchases are copied.
    private(set) var isOn: Bool
    /// The Music app's folder. `nil` when it can't be found, or while this is
    /// off.
    private(set) var folder: URL?
    /// Whether the folder couldn't be read, such as when its disk isn't
    /// connected.
    private(set) var isFolderMissing = false

    /// Whether the folder was looked through since this was turned on or the
    /// app started.
    private(set) var hasLooked = false
    /// The purchases that were copied, by their keys.
    private(set) var copied: Set<String>
    /// The files that need no other look until they change, by their paths.
    @ObservationIgnored private var checked: [String: Version] = [:]
    @ObservationIgnored private var isAccessing = false
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var lookTask: Task<Void, Never>?
    @ObservationIgnored private var laterTask: Task<Void, Never>?
    @ObservationIgnored private var looksAgain = false
    @ObservationIgnored private var library: LibraryStore?
    @ObservationIgnored private var sync: SyncStore?
    @ObservationIgnored private let bookmark: FolderBookmark
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let settlingTime: TimeInterval

    private static let copiedKey = "copiedPurchases"

    /// A file as it was when it was looked at.
    private struct Version: Equatable {
        let size: Int
        let changedAt: Date

        init?(_ path: String) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  let size = attributes[.size] as? Int, let changedAt = attributes[.modificationDate] as? Date else { return nil }
            (self.size, self.changedAt) = (size, changedAt)
        }
    }

    /// - Parameter settlingTime: how many seconds a file stays unchanged before
    ///   it counts as finished.
    init(bookmark: FolderBookmark = .purchases, defaults: UserDefaults = .standard, settlingTime: TimeInterval = 5) {
        (self.bookmark, self.defaults, self.settlingTime) = (bookmark, defaults, settlingTime)
        isOn = bookmark.isSaved
        copied = Set(defaults.stringArray(forKey: Self.copiedKey) ?? [])
    }

    /// Call once the library is open.
    func start(_ library: LibraryStore, sync: SyncStore) {
        (self.library, self.sync) = (library, sync)
        look()
    }

    /// Remembers the folder, and copies what was bought until now. Call it in
    /// the picker's callback.
    func turnOn(_ pickedFolder: URL) {
        turnOff()
        guard bookmark.save(pickedFolder) else {
            library?.errorMessage = "The folder can't be opened. Choose it again."
            return
        }
        isOn = true
        look()
    }

    /// Stops copying. The songs that were copied stay.
    func turnOff() {
        lookTask?.cancel()
        laterTask?.cancel()
        looksAgain = false
        closeFolder()
        checked = [:]
        bookmark.remove()
        (isOn, isFolderMissing, hasLooked) = (false, false, false)
    }

    /// Copies every purchase again. For a library that starts over.
    func forgetCopied() {
        copied = []
        defaults.removeObject(forKey: Self.copiedKey)
    }

    // MARK: - Looking for purchases

    /// Looks for new purchases, once whatever is running is through.
    func look() {
        guard isOn else { return }
        guard lookTask == nil else {
            looksAgain = true
            return
        }
        lookTask = Task {
            await copyNew()
            lookTask = nil
            if looksAgain {
                looksAgain = false
                look()
            }
        }
    }

    private func lookLater() {
        laterTask?.cancel()
        laterTask = Task {
            do { try await Task.sleep(for: .seconds(max(settlingTime, 0.1))) } catch { return }
            look()
        }
    }

    private func copyNew() async {
        // A device that just joined can't change anything yet.
        guard let library, library.status.isReady, sync?.isGettingLibrary != true else { return }
        guard let folder = openFolder(), let files = await Self.files(in: folder) else {
            if !Task.isCancelled {
                closeFolder()
                isFolderMissing = true
            }
            return
        }
        guard !Task.isCancelled else { return }
        isFolderMissing = false

        var new: [(purchase: Purchase, version: Version)] = [], keys = copied
        for file in files {
            guard let version = Version(file.path), checked[file.path] != version else { continue }
            guard abs(version.changedAt.timeIntervalSinceNow) >= settlingTime else {
                lookLater()
                continue
            }
            let purchase = await Purchase(at: file)
            guard !Task.isCancelled else { return }
            if let purchase, keys.insert(purchase.key).inserted {
                new.append((purchase, version))
            } else {
                checked[file.path] = version
            }
        }
        guard !new.isEmpty else {
            hasLooked = true
            return
        }

        guard !library.isImporting else {
            lookLater()
            return
        }
        // When the import fails, the library says so, and nothing was copied.
        let songs = await library.importSongs(new.map { $0.purchase.file }) ?? []
        copied.formUnion(new.filter { songs.contains($0.purchase.file.standardized.path) }.map { $0.purchase.key })
        defaults.set(copied.sorted(), forKey: Self.copiedKey)
        Log.scan.info("Copied \(songs.count) of \(new.count) new purchases")
        guard !Task.isCancelled else { return }
        hasLooked = true
        // Also those that failed or that the person stopped. They wait until
        // they change or the app starts again.
        for (purchase, version) in new { checked[purchase.file.path] = version }
    }

    private static func files(in folder: URL) async -> [URL]? {
        let walk = Task.detached(priority: .utility) {
            MetadataLoader.collectAudioFiles(in: folder)?.filter {
                $0.pathExtension.lowercased() == "m4a" && !Purchase.isDownloading($0, in: folder)
            }
        }
        return await withTaskCancellationHandler { await walk.value } onCancel: { walk.cancel() }
    }

    // MARK: - The folder

    /// Starts reading and watching the folder, unless it is already.
    private func openFolder() -> URL? {
        if let folder { return folder }
        guard let folder = bookmark.load() else { return nil }
        isAccessing = folder.startAccessingSecurityScopedResource()
        self.folder = folder
        watcher = FolderWatcher(folder) { [weak self] in Task { @MainActor [weak self] in self?.look() } }
        return folder
    }

    private func closeFolder() {
        watcher = nil
        if isAccessing { folder?.stopAccessingSecurityScopedResource() }
        (folder, isAccessing) = (nil, false)
    }
}
#endif
