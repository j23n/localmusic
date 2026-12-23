import Foundation
import SyncKit
import Testing
@testable import LocalMusic

struct LibraryExporterTests {

    // MARK: - Paths

    @Test func paths_areByArtistAndAlbum() {
        let track = Fixtures.track(title: "Song", artist: "Band", album: "Record")
        #expect(LibraryExporter.paths(for: [track]) == [track.id: "Band/Record/Song.mp3"])
    }

    @Test func paths_areUniqueOnDisksThatIgnoreCase() {
        let tracks = [Fixtures.track(title: "Song"), Fixtures.track(title: "SONG"), Fixtures.track(title: "Song")]
        let paths = LibraryExporter.paths(for: tracks)
        #expect(tracks.map { paths[$0.id] } == ["Artist/Album/Song.mp3", "Artist/Album/SONG 2.mp3", "Artist/Album/Song 3.mp3"])
    }

    @Test func fileName_leavesOutWhatNoFileCanHave() {
        #expect(FileName.component("AC/DC: Live\n", or: "x") == "AC-DC- Live-")
        #expect(FileName.component("  ..hidden. ", or: "x") == "hidden")
        #expect(FileName.component("", or: "Song") == "Song")
        #expect(FileName.component("..", or: "Song") == "Song")
        let long = FileName.component(String(repeating: "🎵", count: 100), or: "x")
        #expect(long == String(repeating: "🎵", count: 50))
    }

    @Test func m3u8_hasNoLineThatLooksLikeAComment() {
        let track = Fixtures.track(title: "Two\nLines", artist: "#1 Band", duration: 61.6)
        #expect(LibraryExporter.m3u8([(track, "#1 Band/Album/Two.mp3")]) == """
        #EXTM3U
        #EXTINF:62,#1 Band - Two Lines
        ./#1 Band/Album/Two.mp3

        """)
    }

    // MARK: - Files

    @Test func run_writesSongsAndPlaylists() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let one = try await folder.addSong("One", to: vault), two = try await folder.addSong("Two", to: vault)
        let id = try #require(EntityID.random(kind: Playlist.kind))
        var playlist = Playlist(id: id, name: "Mix")
        playlist.add(playlist.newEntries(for: [two.id, one.id, two.id]))

        let progress = Protected<[LibraryExporter.Progress]>([])
        let summary = try await LibraryExporter(engine: vault.engine).run([one, two], playlists: [playlist], into: folder.url) { new in
            progress.withLock { $0.append(new) }
        }

        #expect(summary.songs == 2)
        #expect(summary.playlists == 1)
        #expect(summary.failed.isEmpty)
        #expect(progress.withLock { $0.last } == .init(completed: 2, total: 2))
        let paths = LibraryExporter.paths(for: [one, two])
        let file = summary.folder.appendingPathComponent(try #require(paths[one.id]))
        #expect(try Data(contentsOf: file) == Data("One".utf8))
        let list = try String(contentsOf: summary.folder.appendingPathComponent("Mix.m3u8"), encoding: .utf8)
        let songs = list.split(separator: "\n").filter { !$0.hasPrefix("#") }.map(String.init)
        #expect(songs == [paths[two.id], paths[one.id], paths[two.id]])
    }

    @Test func run_replacesNothing() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let track = try await folder.addSong("One", to: vault)
        let exporter = LibraryExporter(engine: vault.engine)
        let first = try await exporter.run([track], playlists: [], into: folder.url)
        let second = try await exporter.run([track], playlists: [], into: folder.url)
        #expect(first.folder.lastPathComponent == "LocalMusic Export")
        #expect(second.folder.lastPathComponent == "LocalMusic Export 2")
    }

    @Test func run_goesOnWithoutSongsThatArentHere() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let here = try await folder.addSong("One", to: vault), gone = Fixtures.track(title: "Gone")
        let id = try #require(EntityID.random(kind: Playlist.kind))
        var playlist = Playlist(id: id, name: "Mix")
        playlist.add(playlist.newEntries(for: [gone.id, here.id]))
        let summary = try await LibraryExporter(engine: vault.engine).run([gone, here], playlists: [playlist], into: folder.url)
        #expect(summary.songs == 1)
        #expect(summary.failed == ["Gone"])
        let list = try String(contentsOf: summary.folder.appendingPathComponent("Mix.m3u8"), encoding: .utf8)
        #expect(!list.contains("Gone"))
        #expect(list.contains("One"))
    }

    @Test func run_fetchesASongFromAnotherDeviceAndRemovesItAgain() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), mac = try folder.vault("Mac")
        let track = try await folder.addSong("One", to: phone)
        try await phone.engine.start(savedCode: RecoveryCode())
        try await pair(mac, with: phone)
        _ = try await phone.engine.sync()
        _ = try await phone.engine.uploadBlobs()
        _ = try await mac.engine.sync()
        #expect(!mac.engine.isOnDevice(track.audio))

        let summary = try await LibraryExporter(engine: mac.engine).run([track], playlists: [], into: folder.url)
        #expect(summary.songs == 1)
        let path = try #require(LibraryExporter.paths(for: [track])[track.id])
        #expect(try Data(contentsOf: summary.folder.appendingPathComponent(path)) == Data("One".utf8))
        #expect(!mac.engine.isOnDevice(track.audio))
    }
}
