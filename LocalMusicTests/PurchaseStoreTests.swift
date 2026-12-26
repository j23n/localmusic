#if os(macOS)
import AVFoundation
import Foundation
import SyncKit
import Testing
@testable import LocalMusic

extension TestFolder {
    /// Writes a song as the iTunes Store sells it, or without an `account`, as
    /// a CD that was ripped. Each `song` sounds different.
    @discardableResult
    func purchase(_ path: String, song: Int, title: String = "Song", account: String? = "someone@example.com") async throws -> URL {
        let source = try file("source-\(UUID().uuidString).wav", wav(seconds: 1, pitch: 200 + Double(song) * 50))
        let target = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetAppleM4A) else {
            throw CocoaError(.featureUnsupported)
        }
        var metadata = [Self.tag(.iTunesMetadataSongName, title as NSString)]
        if let account {
            metadata.append(Self.tag(.iTunesMetadataAppleID, account as NSString))
            metadata.append(Self.tag(.iTunesMetadataSongID, NSNumber(value: song)))
        }
        session.metadata = metadata
        try await session.export(to: target, as: .m4a)
        return target
    }

    private static func tag(_ identifier: AVMetadataIdentifier, _ value: any NSCopying & NSObjectProtocol) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        (item.identifier, item.value) = (identifier, value)
        return item
    }
}

struct PurchaseTests {

    @Test func init_recognizesOnlyPurchases() async throws {
        let folder = try TestFolder()
        let bought = try await folder.purchase("bought.m4a", song: 1)
        let ripped = try await folder.purchase("ripped.m4a", song: 2, account: nil)
        let wave = try folder.file("one.wav", wav(seconds: 1))
        let broken = try folder.file("broken.m4a", Data("not a song".utf8))

        #expect(await Purchase(at: bought) != nil)
        #expect(await Purchase(at: ripped) == nil)
        #expect(await Purchase(at: wave) == nil)
        #expect(await Purchase(at: broken) == nil)
    }

    @Test func key_namesThePurchaseAndNotTheFile() async throws {
        let folder = try TestFolder()
        let first = try #require(await Purchase(at: folder.purchase("1.m4a", song: 1)))
        let renamed = try #require(await Purchase(at: folder.purchase("2.m4a", song: 1, title: "Other")))
        let other = try #require(await Purchase(at: folder.purchase("3.m4a", song: 2)))

        #expect(first.key == renamed.key)
        #expect(first.key != other.key)
        #expect(!first.key.contains("someone"))
    }

    @Test func isDownloading_isInTheFolderForUnfinishedFiles() {
        let folder = URL(fileURLWithPath: "/Downloads/Music")
        func isDownloading(_ path: String) -> Bool { Purchase.isDownloading(folder.appendingPathComponent(path), in: folder) }
        #expect(isDownloading("Media/Downloads/1.tmp/song.m4a"))
        #expect(isDownloading("Media/1.tmp/song.m4a"))
        #expect(!isDownloading("Media/Artist/Album/Downloads.m4a"))
    }
}

/// Serialized, because each test waits for the system to say that a folder
/// changed.
@MainActor
@Suite(.serialized)
struct PurchaseStoreTests {
    private let folder: TestFolder
    private let defaults: UserDefaults
    private let library: LibraryStore
    private let sync: SyncStore

    init() async throws {
        folder = try TestFolder()
        defaults = try #require(UserDefaults(suiteName: "PurchaseStoreTests-\(UUID().uuidString)"))
        library = LibraryStore(folderBookmark: FolderBookmark(key: "music", userDefaults: defaults))
        sync = SyncStore(places: folder.places(defaults, hasCloud: false), defaults: defaults)
        let vault = try folder.vault()
        await library.open { vault }
    }

    private var music: URL { folder.url.appendingPathComponent("Music", isDirectory: true) }

    /// As when the app starts.
    private func store(settlingTime: TimeInterval = 0) -> PurchaseStore {
        let store = PurchaseStore(
            bookmark: FolderBookmark(key: "purchases", userDefaults: defaults), defaults: defaults, settlingTime: settlingTime
        )
        store.start(library, sync: sync)
        return store
    }

    private func wait(_ isDone: () -> Bool) async throws {
        for _ in 0..<200 where !isDone() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(isDone())
    }

    @Test func turnOn_copiesPurchasesAndNothingElse() async throws {
        try await folder.purchase("Music/Artist/one.m4a", song: 1)
        try await folder.purchase("Music/Artist/ripped.m4a", song: 2, account: nil)
        try await folder.purchase("Music/Downloads/3.tmp/three.m4a", song: 3)
        let store = store()
        #expect(!store.isOn)
        store.turnOn(music)
        try await wait { store.hasLooked }

        #expect(store.isOn)
        #expect(store.copied.count == 1)
        #expect(library.tracks.count == 1)
        #expect(library.importSummary == nil)
        #expect(library.errorMessage == nil)
        store.turnOff()
    }

    @Test func newPurchase_isCopiedByItself() async throws {
        try await folder.purchase("Music/one.m4a", song: 1)
        let store = store()
        store.turnOn(music)
        try await wait { store.hasLooked }
        #expect(library.tracks.count == 1)

        try await folder.purchase("elsewhere.m4a", song: 2)
        try FileManager.default.createDirectory(at: music.appendingPathComponent("New"), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder.url.appendingPathComponent("elsewhere.m4a"), to: music.appendingPathComponent("New/two.m4a"))
        try await wait { library.tracks.count == 2 }
        store.turnOff()
    }

    @Test func deletedSong_staysDeleted() async throws {
        try await folder.purchase("Music/one.m4a", song: 1)
        let first = store()
        first.turnOn(music)
        try await wait { first.hasLooked }
        library.deleteSongs(Set(library.tracks.map(\.id)))
        await library._testWaitForEdits()

        // The app starts again, and the Music app has written another title.
        try await folder.purchase("Music/one.m4a", song: 1, title: "Other")
        let second = store()
        #expect(second.isOn)
        try await wait { second.hasLooked }
        #expect(library.tracks.isEmpty)

        // The library starts over.
        second.forgetCopied()
        let third = store()
        try await wait { third.hasLooked }
        #expect(library.tracks.count == 1)
        for store in [first, second, third] { store.turnOff() }
    }

    @Test func unfinishedFile_waits() async throws {
        let file = try await folder.purchase("Music/one.m4a", song: 1)
        let store = store(settlingTime: 60)
        store.turnOn(music)
        try await wait { store.hasLooked }
        #expect(library.tracks.isEmpty)

        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: file.path)
        store.look()
        try await wait { library.tracks.count == 1 }
        store.turnOff()
    }

    @Test func otherImport_isWaitedFor() async throws {
        try await folder.purchase("Music/one.m4a", song: 1)
        for pitch in 1...20 { try folder.file("Other/\(pitch).wav", wav(seconds: 1, pitch: Double(pitch * 100))) }
        library.importSongs(from: folder.url.appendingPathComponent("Other"))
        try await wait { library.isImporting }
        let store = store()
        store.turnOn(music)
        try await wait { store.hasLooked }
        #expect(library.tracks.count == 21)
        #expect(library.errorMessage == nil)
        store.turnOff()
    }

    @Test func missingFolder_isSaidUntilItIsBack() async throws {
        try await folder.purchase("Music/one.m4a", song: 1)
        let store = store()
        store.turnOn(music)
        try await wait { store.hasLooked }

        let away = folder.url.appendingPathComponent("Away")
        try FileManager.default.moveItem(at: music, to: away)
        // The bookmark would find the folder under its new name.
        try FileManager.default.removeItem(at: away)
        store.look()
        try await wait { store.isFolderMissing }
        #expect(store.isOn)
        #expect(WindowText.purchases(store).hasPrefix("The folder can't be opened"))

        try await folder.purchase("Music/two.m4a", song: 2)
        store.look()
        try await wait { library.tracks.count == 2 }
        #expect(!store.isFolderMissing)
        store.turnOff()
    }

    @Test func turnOff_stopsCopying() async throws {
        try await folder.purchase("Music/one.m4a", song: 1)
        let store = store()
        store.turnOn(music)
        try await wait { store.hasLooked }
        store.turnOff()
        try await folder.purchase("Music/two.m4a", song: 2)
        store.look()
        try await Task.sleep(for: .seconds(4))
        #expect(library.tracks.count == 1)
        #expect(!self.store().isOn)
    }
}
#endif
