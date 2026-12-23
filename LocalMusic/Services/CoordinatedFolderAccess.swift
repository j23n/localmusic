import Foundation
import SyncKit

/// Reaches the sync folder through file coordination, so that iCloud Drive and
/// other apps' folders work: it fetches files that aren't on this device yet,
/// and says which ones haven't gone up.
struct CoordinatedFolderAccess: FolderAccess {
    /// How long to wait for a file to come down before trying another time.
    var patience: TimeInterval = 60
    /// How long to wait until nobody else uses a file. Without a limit, one
    /// that is never let go would keep a sync from ever ending.
    var lockPatience: TimeInterval = 20

    /// Coordination blocks its thread, so it stays off Swift's own. The
    /// person may be waiting for the first sync.
    private static let queue = DispatchQueue(label: "com.localmusic.syncFolder", qos: .userInitiated, attributes: .concurrent)

    private func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async { continuation.resume(with: Result { try body() }) }
        }
    }

    func listFiles(in folder: URL) async throws -> [String] {
        try await run {
            guard (try? folder.checkResourceIsReachable()) == true else {
                // There are no files while nobody has made the folder. When
                // the picked folder can't be reached, there's no telling.
                guard Self.parentIsReachable(folder) else { throw CocoaError(.fileReadNoPermission) }
                return []
            }
            return try Self.files(in: folder, path: "")
        }
    }

    /// Whether some folder above `url` can be listed.
    private static func parentIsReachable(_ url: URL) -> Bool {
        var parent = url.deletingLastPathComponent()
        while parent.path.count > 1 {
            if (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) != nil { return true }
            // Only SyncKit's own folders may be missing.
            guard parent.path.contains("/" + SyncFolderStore.subfolder) else { return false }
            parent.deleteLastPathComponent()
        }
        return false
    }

    /// Lists with `contentsOfDirectory`, because an enumerator resolves links
    /// and leaves the folder that the app may read.
    private static func files(in folder: URL, path: String) throws -> [String] {
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])
        } catch CocoaError.fileReadNoSuchFile {
            // Its last file was deleted just now.
            return []
        }
        var result: [String] = []
        for item in contents {
            if try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                result += try files(in: item, path: path + item.lastPathComponent + "/")
            } else {
                result.append(path + realName(of: item.lastPathComponent))
            }
        }
        return result
    }

    /// A file that iCloud Drive hasn't fetched may show as `.<name>.icloud`.
    static func realName(of name: String) -> String {
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 else { return name }
        return String(name.dropFirst().dropLast(7))
    }

    private static func placeholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
    }

    private static func exists(_ url: URL) -> Bool {
        [url, placeholder(for: url)].contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    func fileExists(at url: URL) async -> Bool { Self.exists(url) }

    func readData(at url: URL) async throws -> Data {
        try await fetch(url)
        return try await run {
            try Self.coordinate(url, for: lockPatience) { coordinator, error in
                var result: Result<Data, any Error>?
                coordinator.coordinate(readingItemAt: url, options: [], error: &error) { url in
                    result = Result { try Data(contentsOf: url) }
                }
                return result
            }
        }
    }

    /// Waits until the file is on this device. Reading it at once would block
    /// for as long as there's no connection.
    private func fetch(_ url: URL) async throws {
        let deadline = Date(timeIntervalSinceNow: patience)
        var hasAsked = false
        while !Self.isHere(url) {
            guard Self.exists(url) else { throw CocoaError(.fileReadNoSuchFile) }
            if !hasAsked { try FileManager.default.startDownloadingUbiquitousItem(at: url) }
            hasAsked = true
            guard Date() < deadline else { throw CocoaError(.fileReadUnknown) }
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    private static func isHere(_ url: URL) -> Bool {
        var url = url
        url.removeAllCachedResourceValues()
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true, let status = values.ubiquitousItemDownloadingStatus else { return true }
        return status != .notDownloaded
    }

    func createFile(at url: URL, with data: Data) async throws -> Bool {
        try await run {
            // Written here first, so that nobody sees half a file.
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try data.write(to: temporary)
            return try Self.coordinate(url, for: lockPatience) { coordinator, error in
                var result: Result<Bool, any Error>?
                coordinator.coordinate(writingItemAt: url, options: [], error: &error) { url in
                    result = Result {
                        if Self.exists(url) { return false }
                        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                        do {
                            try FileManager.default.moveItem(at: temporary, to: url)
                            return true
                        } catch CocoaError.fileWriteFileExists {
                            return false
                        }
                    }
                }
                return result
            }
        }
    }

    func removeFile(at url: URL, in folder: URL) async throws {
        try await run {
            if Self.exists(url) {
                try Self.coordinate(url, for: lockPatience) { coordinator, error in
                    var result: Result<Void, any Error>?
                    coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &error) { url in
                        result = Result {
                            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
                        }
                    }
                    return result
                }
            }
            // `rmdir` leaves a folder that isn't empty.
            var parent = url.deletingLastPathComponent()
            while parent.path.hasPrefix(folder.path + "/"), rmdir(parent.path) == 0 { parent.deleteLastPathComponent() }
        }
    }

    /// Outside iCloud Drive, a file counts as safe once it's written: there's
    /// no way to ask.
    func isUploaded(at url: URL) async throws -> Bool {
        var url = url
        url.removeAllCachedResourceValues()
        guard FileManager.default.fileExists(atPath: url.path) else { return Self.exists(url) }
        let values = try url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey])
        return values.isUbiquitousItem != true || values.ubiquitousItemIsUploaded == true
    }

    /// `NSFileCoordinator.cancel()` may be called from any thread.
    private struct Coordinator: @unchecked Sendable {
        let value = NSFileCoordinator(filePresenter: nil)
    }

    /// Runs one coordinated access and throws its error, or the one that kept
    /// it from running. An access that has begun isn't cut off.
    private static func coordinate<T>(_ url: URL, for lockPatience: TimeInterval,
                                      _ access: (NSFileCoordinator, inout NSError?) -> Result<T, any Error>?) throws -> T {
        let coordinator = Coordinator()
        let timeout = Task.detached {
            try await Task.sleep(for: .seconds(lockPatience))
            Log.sync.warning("Gave up waiting for \(url.lastPathComponent) in the sync folder")
            coordinator.value.cancel()
        }
        defer { timeout.cancel() }
        var error: NSError?
        let result = access(coordinator.value, &error)
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
