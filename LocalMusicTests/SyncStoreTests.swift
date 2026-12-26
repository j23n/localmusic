import Foundation
import SyncKit
import SyncKitUI
import Testing
@testable import LocalMusic

/// Two devices, each with its stores as the app sets them up.
@MainActor
struct SyncStoreTests {

    @Test func sync_bringsSongsPlaylistsAndFiles() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        try await folder.addSong("One", artwork: Data("picture".utf8), to: phone.vault)
        try await phone.library.reload()
        phone.library.createPlaylist(name: "Mix")
        await phone.library._testWaitForEdits()
        try await pairUp(phone, pad)

        let track = try #require(pad.library.tracks.first)
        #expect(pad.library.playlists.map(\.name) == ["Mix"])
        try await syncUntil([phone, pad]) { pad.library.blobsElsewhere.isEmpty }
        #expect(pad.library.isOnDevice(track))
        #expect(try await pad.vault.engine.read(track.audio) == Data("One".utf8))
    }

    @Test func withoutKeepingAllSongs_onlyArtworkComes() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        pad.sync.keepsAllSongs = false
        try await folder.addSong("One", artwork: Data("picture".utf8), to: phone.vault)
        try await pairUp(phone, pad)

        let track = try #require(pad.library.tracks.first), artwork = try #require(track.artwork)
        try await syncUntil([phone, pad]) { !pad.library.blobsElsewhere.contains(artwork) }
        #expect(!pad.library.isOnDevice(track))
        #expect(await service(pad).transfers().download == nil)

        // Once it's downloaded, it can go again.
        try await pad.vault.engine.download(track.audio)
        await pad.library.refreshBlobs()
        #expect(pad.library.isOnDevice(track))
        #expect(try await pad.sync.removeDownloads(of: [track]) == 1)
        #expect(!pad.library.isOnDevice(track))
    }

    @Test func removedDevice_saysSo() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        try await pairUp(phone, pad)
        #expect(pad.sync.isOn && pad.sync.questions == 0)
        let other = try #require(await phone.vault.engine.devices().first { !$0.isThisDevice })
        _ = try await phone.vault.engine.remove(other.id)
        try await sync(pad)
        #expect(!pad.sync.isOn)
        #expect(pad.sync.questions == 1)
    }

    /// Both answers to the card that says so.
    @Test(arguments: [true, false])
    func playlistDeletedHereAndChangedElsewhere_staysAndSaysSo(deletesAgain: Bool) async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        try await folder.addSong("One", to: phone.vault)
        try await phone.library.reload()
        phone.library.createPlaylist(name: "Mix")
        await phone.library._testWaitForEdits()
        try await pairUp(phone, pad)

        let mix = try #require(phone.library.playlists.first).id, song = try #require(pad.library.tracks.first).id
        phone.library.deletePlaylists([mix])
        await phone.library._testWaitForEdits()
        pad.library.add([song], to: mix)
        await pad.library._testWaitForEdits()
        for device in [phone, pad, phone] { try await sync(device) }
        #expect(phone.sync.questions == 1)
        #expect(phone.library.playlists.map(\.id) == [mix])
        #expect(pad.sync.questions == 0)

        let service = service(phone)
        #expect(await service.title(of: mix) == "Mix")
        if deletesAgain { try await service.delete(mix) } else { try await service.keep(mix) }
        for device in [phone, pad, phone] { try await sync(device) }
        #expect(phone.sync.questions == 0)
        #expect(phone.library.playlists.map(\.id) == (deletesAgain ? [] : [mix]))
        #expect(pad.library.playlists.map(\.id) == (deletesAgain ? [] : [mix]))
    }

    /// Deleting a song that came back takes it out of the playlists too.
    @Test func songDeletedHereAndAddedElsewhere_staysAndSaysSo() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        try await pairUp(phone, pad)
        let song = try await folder.addSong("One", to: phone.vault).id
        try await phone.library.reload()
        try await sync(phone)
        phone.library.deleteSongs([song])
        await phone.library._testWaitForEdits()
        try await folder.addSong("One", to: pad.vault)
        for device in [phone, pad, phone] { try await sync(device) }
        #expect(phone.sync.questions == 1)
        #expect(phone.library.tracks.map(\.id) == [song])

        let mix = try #require(phone.library.createPlaylist(name: "Mix")).id
        phone.library.add([song], to: mix)
        await phone.library._testWaitForEdits()
        try await service(phone).delete(song)
        #expect(phone.library.tracks.isEmpty)
        #expect(phone.library.playlist(mix)?.entries.isEmpty == true)
        try await sync(phone)
        #expect(phone.sync.questions == 0)
    }

    /// Songs that were only elsewhere are fetched first, and the library goes
    /// on without sync.
    @Test func turningSyncOff_keepsTheLibraryHere() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        pad.sync.keepsAllSongs = false
        try await folder.addSong("One", to: phone.vault)
        try await pairUp(phone, pad)
        let track = try #require(pad.library.tracks.first), service = service(pad)
        try await phone.vault.engine.uploadBlobs()
        try await sync(pad)
        #expect(!pad.library.isOnDevice(track))
        #expect(pad.sync.model?.summary.title == "Up to date")

        try await service.fetchEverything()
        try await service.turnOff()
        try await sync(pad)
        #expect(!pad.sync.isOn && pad.sync.model?.summary.kind == .off)
        #expect(pad.library.isOnDevice(track))
        pad.library.createPlaylist(name: "Mix")
        await pad.library._testWaitForEdits()
        #expect(pad.library.errorMessage == nil)
        #expect(try await pad.vault.playlists().map(\.name) == ["Mix"])
    }

    // MARK: - What the shared screens ask

    @Test func contents_namesWhatIsHere() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), service = service(phone)
        #expect(await service.contents() == nil)
        phone.library.createPlaylist(name: "Mix")
        #expect(await service.contents()?.text == "1 playlist")
        let shared = SharedArtwork(), artwork = Data("picture".utf8)
        for title in ["One", "Two"] { try await folder.addSong(title, artwork: artwork, to: phone.vault, sharing: shared) }
        await phone.library._testWaitForEdits()
        try await phone.library.reload()
        #expect(await service.contents() == SyncContents("2 songs and 1 playlist", bytes: Int64("OneTwopicture".utf8.count)))
    }

    @Test func transfers_countSongsThatAreElsewhere() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), pad = try await device("Pad", folder)
        for title in ["One", "Two"] { try await folder.addSong(title, artwork: Data(title.utf8), to: phone.vault) }
        try await phone.library.reload()
        try await phone.vault.engine.start(savedCode: RecoveryCode())
        #expect(await service(phone).transfers() == SyncTransfers(uploadsLeft: 4))
        try await pair(pad.vault, with: phone.vault)
        _ = try await pad.vault.engine.sync()
        try await pad.library.reload()
        #expect(await service(pad).transfers() == SyncTransfers(download: SyncProgress(done: 0, total: 2, unit: "songs")))
    }

    @Test func offer_comesWithTheFirstSong() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder), model = try #require(phone.sync.model)
        #expect(!model.offersSync)
        try await folder.addSong("One", to: phone.vault)
        try await phone.library.reload()
        try await sync(phone)
        #expect(model.offersSync)
        try await phone.vault.engine.start(savedCode: RecoveryCode())
        try await sync(phone)
        #expect(!model.offersSync && phone.sync.isOn)
    }

    /// A build that isn't signed for iCloud works, and offers other places.
    @Test func withoutICloud_syncsThroughAFolder() async throws {
        let folder = try TestFolder(), phone = try await device("Phone", folder, hasCloud: false), pad = try await device("Pad", folder, hasCloud: false)
        try await folder.addSong("One", to: phone.vault)
        try await phone.library.reload()
        try await sync(phone)
        #expect(phone.sync.questions == 0 && !phone.sync.isOn)
        #expect(!phone.sync.places.hasStore)
        await #expect(throws: ObjectStoreError.self) { try await phone.vault.engine.start(savedCode: RecoveryCode()) }

        let picked = folder.url.appendingPathComponent("Picked")
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
        for places in [phone.sync.places, pad.sync.places] { try places.tryFolder(picked) }
        try phone.sync.places.makeFolder()
        try await pairUp(phone, pad)
        for places in [phone.sync.places, pad.sync.places] { places.keep() }

        let track = try #require(pad.library.tracks.first)
        try await syncUntil([phone, pad]) { pad.library.isOnDevice(track) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: picked.path) == ["LocalMusic Sync"])
        #expect(!FileManager.default.fileExists(atPath: folder.url.appendingPathComponent("shared").path))
        // What the app says about errors names that place.
        phone.library.show(ObjectStoreError.unavailable(SyncPlaceStore.folderGone))
        #expect(phone.library.errorMessage == "LocalMusic can’t open its folder.")
    }

    // MARK: - Helpers

    private struct Device {
        let vault: MusicVault
        let library: LibraryStore
        let sync: SyncStore
    }

    private func device(_ name: String, _ folder: TestFolder, hasCloud: Bool = true) async throws -> Device {
        let defaults = try #require(UserDefaults(suiteName: "LocalMusicTests-\(UUID().uuidString)")), places = folder.places(defaults, hasCloud: hasCloud)
        let device = Device(vault: try folder.vault(name, places), library: LibraryStore(), sync: SyncStore(places: places, defaults: defaults))
        await device.library.open { device.vault }
        await device.sync.start(device.library)
        return device
    }

    private func service(_ device: Device) -> MusicSync {
        MusicSync(vault: device.vault, library: device.library, places: device.sync.places, cloud: nil) { device.sync.keepsAllSongs }
    }

    private func pairUp(_ old: Device, _ new: Device) async throws {
        try await old.vault.engine.start(savedCode: RecoveryCode())
        try await sync(old)
        try await pair(new.vault, with: old.vault)
        for device in [new, old] { try await sync(device) }
        #expect(new.sync.isOn && !new.sync.isGettingLibrary)
    }

    private func sync(_ device: Device) async throws { try await device.sync.syncAlone() }

    /// Files go up and down after a sync, on their own.
    private func syncUntil(_ devices: [Device], _ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() {
            for device in devices { try await sync(device) }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(condition())
    }
}
