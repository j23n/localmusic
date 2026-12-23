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

    // MARK: - iCloud

    @Test func place_isICloudUnlessAFolderWasPicked() async throws {
        let folder = try TestFolder(), cloud = MemoryCloud(), bookmark = try self.bookmark(folder)
        #expect(try SyncStore(cloud: cloud, bookmark: bookmark, defaults: defaults()).place == .folder)
        let empty = try FolderBookmark(key: "none", userDefaults: defaults())
        #expect(try SyncStore(cloud: cloud, bookmark: empty, defaults: defaults()).place == .iCloud)
        let sync = try SyncStore(cloud: nil, bookmark: empty, defaults: defaults())
        #expect(sync.place == .folder)
        #expect(!sync.isPlaceReady)
    }

    @Test func iCloud_bringsSongsWithoutAFolder() async throws {
        let folder = try TestFolder(), cloud = MemoryCloud()
        let phone = try await device("Phone", folder, cloud: cloud), pad = try await device("Pad", folder, cloud: cloud)
        #expect(phone.sync.isPlaceReady && phone.sync.folder == nil)
        try await folder.addSong("One", to: #require(phone.library.vault))
        try await pairUp(phone, pad)
        let track = try #require(pad.library.tracks.first)
        try await syncUntil([phone, pad]) { pad.library.isOnDevice(track) }
        #expect(cloud.count > 0)
    }

    @Test func place_staysOnceSyncIsOn() async throws {
        let folder = try TestFolder(), defaults = try self.defaults()
        let phone = try await device("Phone", folder, cloud: MemoryCloud(), defaults: defaults)
        phone.sync.choose(.folder)
        #expect(phone.sync.place == .folder && !phone.sync.isPlaceReady)
        phone.sync.choose(.iCloud)
        try await phone.sync.engine?.start(savedCode: RecoveryCode())
        try await phone.sync.afterChangingVault()
        #expect(!phone.sync.canChangePlace)
        phone.sync.choose(.folder)
        #expect(phone.sync.place == .iCloud)

        // A build without iCloud must not go on in some folder.
        let other = SyncStore(cloud: nil, bookmark: FolderBookmark(key: "none", userDefaults: defaults), defaults: defaults)
        await other.start(phone.library)
        await other.sync()
        #expect(other.place == .iCloud && !other.isPlaceReady)
        #expect(other.problem == SyncMessage.noCloud)
    }

    @Test func buildWithoutICloud_goesBackToAFolderWhileSyncIsOff() async throws {
        let folder = try TestFolder(), defaults = try self.defaults()
        let phone = try await device("Phone", folder, cloud: MemoryCloud(), defaults: defaults)
        phone.sync.choose(.folder)
        phone.sync.choose(.iCloud)
        let other = SyncStore(cloud: nil, bookmark: FolderBookmark(key: "none", userDefaults: defaults), defaults: defaults)
        #expect(other.place == .iCloud)
        await other.start(phone.library)
        #expect(other.place == .folder)
    }

    @Test(arguments: [SyncWarning.cloudCleared, .cloudAccountChanged])
    func changedICloud_asksBeforeAnythingSyncs(warning: SyncWarning) async throws {
        let folder = try TestFolder(), cloud = MemoryCloud(), phone = try await device("Phone", folder, cloud: cloud)
        try await folder.addSong("One", to: #require(phone.library.vault))
        try await phone.sync.engine?.start(savedCode: RecoveryCode())
        try await phone.sync.afterChangingVault()
        cloud.removeAll()
        cloud.fail(with: warning == .cloudCleared ? CloudDataCleared() : CloudAccountChanged())
        await phone.sync.sync()
        try await until { phone.sync.warnings == [warning] }
        #expect(phone.sync.problem != nil)
        #expect(cloud.count == 0)

        try await phone.sync.startAgainInCloud()
        #expect(phone.sync.warnings.isEmpty)
        #expect(phone.sync.problem == nil)
        #expect(cloud.count > 0)
    }

    @Test func unavailableICloud_saysWhy() async throws {
        let folder = try TestFolder(), cloud = MemoryCloud(), phone = try await device("Phone", folder, cloud: cloud)
        try await phone.sync.engine?.start(savedCode: RecoveryCode())
        cloud.fail(with: ObjectStoreError.unavailable("Your iCloud storage is full"))
        await phone.sync.sync()
        #expect(phone.sync.problem == "iCloud can't be used right now: Your iCloud storage is full.")
    }

    // MARK: - Helpers

    private struct Device {
        let library: LibraryStore
        let sync: SyncStore
    }

    private func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: "LocalMusicTests-\(UUID().uuidString)")) }

    /// Of a folder that all devices share.
    private func bookmark(_ folder: TestFolder) throws -> FolderBookmark {
        let shared = folder.url.appendingPathComponent("shared"), bookmark = FolderBookmark(key: "folder", userDefaults: try defaults())
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        try #require(bookmark.save(shared))
        return bookmark
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(condition())
    }

    /// - Parameter cloud: `nil` to sync through a folder.
    private func device(_ name: String, _ folder: TestFolder, cloud: MemoryCloud? = nil, defaults: UserDefaults? = nil) async throws -> Device {
        let defaults = try defaults ?? self.defaults()
        let bookmark = try cloud == nil ? self.bookmark(folder) : FolderBookmark(key: "none", userDefaults: defaults)
        let sync = SyncStore(cloud: cloud, access: LocalFolderAccess(), bookmark: bookmark, defaults: defaults)
        let device = Device(library: LibraryStore(), sync: sync)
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
