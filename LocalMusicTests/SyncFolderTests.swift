import Foundation
import SyncKit
import Testing
@testable import LocalMusic

/// The sync folder and how the app reaches it, on the local file system.
struct SyncFolderTests {

    @Test func store_createsReadsListsAndDeletes() async throws {
        let folder = try TestFolder(), store = SyncFolderStore(), access = CoordinatedFolderAccess()
        store.use(folder.url, access: access)
        #expect(try await store.list("log/") == [])

        try await store.create("log/a/1", Data("one".utf8))
        try await store.create("log/b/1", Data("two".utf8))
        #expect(try await store.list("log/").sorted() == ["log/a/1", "log/b/1"])
        #expect(try await store.get("log/a/1") == Data("one".utf8))
        #expect(try await store.isStored("log/a/1"))
        await #expect(throws: ObjectStoreError.alreadyExists("log/a/1")) { try await store.create("log/a/1", Data()) }
        #expect(try await store.get("log/a/1") == Data("one".utf8))
        await #expect(throws: ObjectStoreError.notFound("log/c/1")) { try await store.get("log/c/1") }

        try await store.delete("log/a/1")
        try await store.delete("log/a/1")
        let objects = folder.url.appendingPathComponent(SyncFolderStore.subfolder)
        #expect(!FileManager.default.fileExists(atPath: objects.appendingPathComponent("log/a").path))
        #expect(FileManager.default.fileExists(atPath: objects.path))
        #expect(try await store.list("log/") == ["log/b/1"])
    }

    /// An unreachable folder must not look like an empty one.
    @Test func store_throwsWhenTheFolderIsGone() async throws {
        let folder = try TestFolder(), store = SyncFolderStore()
        store.use(folder.url.appendingPathComponent("gone"), access: CoordinatedFolderAccess())
        await #expect(throws: ObjectStoreError.self) { try await store.list("log/") }
        store.use(nil, access: CoordinatedFolderAccess())
        await #expect(throws: ObjectStoreError.self) { try await store.list("log/") }
    }

    @Test func store_canBePickedItself() async throws {
        let folder = try TestFolder(), store = SyncFolderStore()
        store.use(folder.url, access: CoordinatedFolderAccess())
        try await store.create("log/a/1", Data("one".utf8))
        store.use(folder.url.appendingPathComponent(SyncFolderStore.subfolder), access: CoordinatedFolderAccess())
        #expect(try await store.list("log/") == ["log/a/1"])
    }

    @Test func realName_undoesPlaceholders() {
        #expect(CoordinatedFolderAccess.realName(of: ".1.icloud") == "1")
        #expect(CoordinatedFolderAccess.realName(of: "1") == "1")
        #expect(CoordinatedFolderAccess.realName(of: ".DS_Store") == ".DS_Store")
    }

    @Test func bookmark_remembersAFolder() throws {
        let folder = try TestFolder(), suite = "LocalMusicTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let bookmark = FolderBookmark(key: "folder", userDefaults: defaults)
        #expect(bookmark.load() == nil)
        #expect(bookmark.save(folder.url))
        #expect(bookmark.load()?.resolvingSymlinksInPath().path == folder.url.resolvingSymlinksInPath().path)
    }

    @Test func sharedSong_hasASafeName() {
        var track = Fixtures.track(title: "../AC/DC: Live")
        #expect(SharedSong.fileName(for: track) == "-AC-DC- Live.mp3")
        track.title = "  "
        #expect(SharedSong.fileName(for: track) == "Song.mp3")
    }
}
