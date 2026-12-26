import Foundation
import SyncKit
@testable import LocalMusic

/// Secrets in memory, in place of the Keychain, so that tests leave the real
/// library alone.
final class MemorySecrets: SecretStore {
    private let values = Protected<[String: Data]>([:])

    func read(_ name: String) throws -> Data? { values.withLock { $0[name] } }
    func write(_ name: String, _ data: Data) throws { values.withLock { $0[name] = data } }
    func remove(_ name: String) throws { values.withLock { $0[name] = nil } }
}

extension SyncStore {
    /// Syncs once whatever is running is through. `sync()` does nothing then.
    func syncAlone() async throws {
        while isSyncing { try await Task.sleep(for: .milliseconds(10)) }
        await sync()
    }
}

/// A folder for one test, with vaults for several devices that sync through
/// one folder. It's deleted when the test ends.
final class TestFolder: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("LocalMusicTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    /// Where all of them sync, in place of iCloud.
    var place: SyncPlace { .other(FolderObjectStore(folder: url.appendingPathComponent("shared"))) }

    /// The vault of the device called `name`.
    func vault(_ name: String = "Phone", _ place: SyncPlace? = nil) throws -> MusicVault {
        MusicVault(engine: try SyncEngine(
            app: MusicVault.app, folder: url.appendingPathComponent("device-\(name)"), store: (place ?? self.place).store,
            secrets: MemorySecrets(), deviceName: name, deviceKind: "iphone"
        ))
    }

    /// Writes a file with `content`, and returns where it is.
    @discardableResult
    func file(_ path: String, _ content: Data) throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: file)
        return file
    }

    /// Adds a song whose audio is the bytes of `title`.
    @discardableResult
    func addSong(_ title: String, artwork: Data? = nil, lyrics: TrackLyrics = .init(), to vault: MusicVault,
                 sharing shared: SharedArtwork = SharedArtwork()) async throws -> Track {
        let file = try file("import/\(title).mp3", Data(title.utf8))
        var metadata = SongMetadata(title: title)
        (metadata.artwork, metadata.lyrics) = (artwork, lyrics)
        let track = try await vault.addSong(MusicVault.trackID(forFileAt: file), fileAt: file, metadata: metadata, artwork: shared)
        guard let track else { throw CocoaError(.fileNoSuchFile) }
        return track
    }
}

/// Puts `new` into the vault of `old`, as two people comparing numbers do.
func pair(_ new: MusicVault, with old: MusicVault, keepingEdits: Bool = true) async throws {
    let code = PairingCode(app: MusicVault.app.id), offeredAt = Date()
    try await new.engine.requestToJoin(with: code, keepingEdits: keepingEdits)
    _ = try await old.engine.joinRequest(for: code, offeredAt: offeredAt)
    _ = try await new.engine.continueJoining(with: code)
    guard let request = try await old.engine.joinRequest(for: code, offeredAt: offeredAt) else { throw SyncError.notReady }
    try await new.engine.confirmJoining(with: code)
    try await old.engine.approve(request, for: code, offeredAt: offeredAt)
    guard try await new.engine.continueJoining(with: code) == .joined else { throw SyncError.notReady }
}
