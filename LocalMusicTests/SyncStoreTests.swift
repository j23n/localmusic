import Foundation
import SyncKit
import Testing
@testable import LocalMusic

/// Two devices, each with its stores as the app sets them up.
@MainActor
struct SyncStoreTests {

    @Test func sync_bringsSongsPlaylistsAndFiles() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        let vault = try #require(phone.library.vault)
        try await folder.addSong("One", artwork: Data("picture".utf8), to: vault)
        try await phone.library.reload()
        phone.library.createPlaylist(name: "Mix")
        await phone.library._testWaitForEdits()
        try await pairUp(phone, pad)

        let track = try #require(pad.library.tracks.first)
        #expect(pad.library.playlists.map(\.name) == ["Mix"])
        #expect(pad.sync.devices.count == 2)
        try await syncUntil([phone, pad]) { pad.library.blobsElsewhere.isEmpty }
        #expect(pad.library.isOnDevice(track))
        #expect(try await pad.sync.engine?.read(track.audio) == Data("One".utf8))
    }

    @Test func withoutKeepingAllSongs_onlyArtworkComes() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        pad.sync.keepsAllSongs = false
        try await folder.addSong("One", artwork: Data("picture".utf8), to: #require(phone.library.vault))
        try await pairUp(phone, pad)

        let track = try #require(pad.library.tracks.first), artwork = try #require(track.artwork)
        try await syncUntil([phone, pad]) { !pad.library.blobsElsewhere.contains(artwork) }
        #expect(!pad.library.isOnDevice(track))

        // Once it's downloaded, it can go again.
        try await pad.sync.engine?.download(track.audio)
        await pad.library.refreshBlobs()
        #expect(pad.library.isOnDevice(track))
        #expect(await pad.sync.removeDownloads(of: [track]) == 1)
        #expect(!pad.library.isOnDevice(track))
    }

    @Test func removedDevice_saysSo() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        try await pairUp(phone, pad)
        let other = try #require(phone.sync.devices.first { !$0.isThisDevice })
        try await phone.sync.remove(other.id)
        #expect(phone.sync.devices.count == 1)
        await pad.sync.sync()
        #expect(pad.sync.phase == .removed)
    }

    @Test func changedRecoveryCode_warnsUntilDismissed() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        let code = RecoveryCode()
        try await pairUp(phone, pad, code: code)
        try await phone.sync.engine?.changeRecoveryCode(from: code, to: RecoveryCode())
        await pad.sync.sync()
        await pad.sync.sync()
        #expect(pad.sync.warnings == [.recoveryCodeChanged])
        pad.sync.dismissRecoveryCodeWarning()
        #expect(pad.sync.warnings.isEmpty)
    }

    @Test func withoutAFolder_nothingHappens() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder)
        phone.sync.store.use(nil, access: LocalFolderAccess())
        await #expect(throws: ObjectStoreError.self) { try await phone.sync.engine?.start(savedCode: RecoveryCode()) }
        await phone.sync.sync()
        #expect(phone.sync.phase == .off)
    }

    // MARK: - Helpers

    private struct Device {
        let library: LibraryStore
        let sync: SyncStore
    }

    private func device(_ name: String, _ folder: TestFolder) async throws -> Device {
        let suite = "LocalMusicTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let shared = folder.url.appendingPathComponent("shared")
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let bookmark = FolderBookmark(key: "folder", userDefaults: defaults)
        try #require(bookmark.save(shared))
        let device = Device(library: LibraryStore(), sync: SyncStore(access: LocalFolderAccess(), bookmark: bookmark, defaults: defaults))
        let vault = MusicVault(engine: try SyncEngine(
            app: MusicVault.app, folder: folder.url.appendingPathComponent(name), store: device.sync.store,
            secrets: MemorySecrets(), deviceName: name, deviceKind: "iphone"
        ))
        await device.library.open { vault }
        await device.sync.start(device.library)
        return device
    }

    private func pairUp(_ old: Device, _ new: Device, code: RecoveryCode = RecoveryCode()) async throws {
        let first = try #require(old.library.vault), second = try #require(new.library.vault)
        try await first.engine.start(savedCode: code)
        try await old.sync.afterChangingVault()
        try await pair(second, with: first)
        try await new.sync.afterChangingVault()
        await old.sync.sync()
        #expect(new.sync.phase == .on)
    }

    /// Files go up and down after a sync, on their own.
    private func syncUntil(_ devices: [Device], _ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() {
            for device in devices { await device.sync.sync() }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(condition())
    }
}
