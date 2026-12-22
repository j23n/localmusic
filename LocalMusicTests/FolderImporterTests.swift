import Foundation
import SyncKit
import Testing
@testable import LocalMusic

struct FolderImporterTests {

    @Test func run_importsSongsAndPlaylists() async throws {
        let folder = try TestFolder(), vault = try folder.vault(), music = try makeMusic(folder)
        let progress = Protected<[FolderImporter.Progress]>([])
        let summary = try await FolderImporter(vault: vault).run(music) { update in progress.withLock { $0.append(update) } }

        #expect(summary == .init(added: 2, alreadyThere: 1, playlists: 1, missingInPlaylists: 1))
        #expect(progress.withLock { $0.last } == .init(completed: 3, total: 3))

        let tracks = try await vault.tracks()
        #expect(tracks.count == 2)
        #expect(tracks.allSatisfy { $0.fileExtension == "wav" })
        #expect(tracks.map { $0.duration.rounded() }.sorted() == [1, 2])

        let playlist = try #require(try await vault.playlists().first)
        #expect(playlist.name == "Mix")
        let names = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0.duration.rounded()) })
        #expect(playlist.entries.map { names[$0.track] } == [2, 1, 2])
    }

    @Test func run_againAddsOnlyWhatIsNew() async throws {
        let folder = try TestFolder(), vault = try folder.vault(), music = try makeMusic(folder)
        _ = try await FolderImporter(vault: vault).run(music)
        try folder.file("Music/three.wav", wav(seconds: 1, pitch: 880))
        let summary = try await FolderImporter(vault: vault).run(music)

        #expect(summary == .init(added: 1, alreadyThere: 3))
        #expect(try await vault.tracks().count == 3)
        #expect(try await vault.playlists().count == 1)
    }

    @Test func run_missingFolderThrows() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        await #expect(throws: FolderImporter.Failure.self) {
            try await FolderImporter(vault: vault).run(folder.url.appendingPathComponent("missing"))
        }
    }

    @Test func path_isInsideTheFolder() {
        let folder = URL(fileURLWithPath: "/music")
        #expect(FolderImporter.path(of: URL(fileURLWithPath: "/music/sub/./a.m3u"), in: folder) == "sub/a.m3u")
        #expect(FolderImporter.path(of: URL(fileURLWithPath: "/other/a.m3u"), in: folder) == "/other/a.m3u")
    }

    /// Two songs, one of them twice, and a playlist with a file that's gone.
    private func makeMusic(_ folder: TestFolder) throws -> URL {
        try folder.file("Music/one.wav", wav(seconds: 1))
        try folder.file("Music/Album/two.wav", wav(seconds: 2))
        try folder.file("Music/Album/two copy.wav", wav(seconds: 2))
        try folder.file("Music/Mix.m3u", Data("#EXTM3U\nAlbum/two.wav\none.wav\ngone.wav\nAlbum/two copy.wav\n".utf8))
        return folder.url.appendingPathComponent("Music", isDirectory: true)
    }
}
