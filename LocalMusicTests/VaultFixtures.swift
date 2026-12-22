import Foundation
import SyncKit
@testable import LocalMusic

/// Secrets in memory, in place of the Keychain, which an unsigned test host
/// can't use.
final class MemorySecrets: SecretStore {
    private let values = Protected<[String: Data]>([:])

    func read(_ name: String) throws -> Data? { values.withLock { $0[name] } }
    func write(_ name: String, _ data: Data) throws { values.withLock { $0[name] = data } }
    func remove(_ name: String) throws { values.withLock { $0[name] = nil } }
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

    /// The vault of the device called `name`.
    func vault(_ name: String = "Phone") throws -> MusicVault {
        let store = SyncFolderStore()
        store.use(url.appendingPathComponent("shared"), access: LocalFolderAccess())
        return MusicVault(engine: try SyncEngine(
            app: MusicVault.app, folder: url.appendingPathComponent("device-\(name)"), store: store,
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

/// A playable WAV file: a mono tone of 8 kHz. Each `pitch` gives another file.
func wav(seconds: Double, pitch: Double = 440) -> Data {
    let rate = 8000, count = Int(seconds * Double(rate))
    func bytes(_ value: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
    var data = Data("RIFF".utf8) + bytes(36 + count * 2, 4) + Data("WAVEfmt ".utf8)
    data += bytes(16, 4) + bytes(1, 2) + bytes(1, 2) + bytes(rate, 4) + bytes(rate * 2, 4) + bytes(2, 2) + bytes(16, 2)
    data += Data("data".utf8) + bytes(count * 2, 4)
    for sample in 0..<count {
        data += bytes(Int(8000 * sin(2 * .pi * pitch * Double(sample) / Double(rate))), 2)
    }
    return data
}
