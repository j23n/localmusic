import Foundation
import SyncKit
import Testing
@testable import LocalMusic

struct MusicVaultTests {

    // MARK: - Songs

    @Test func addSong_keepsMetadataAudioArtworkAndLyrics() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let lyrics = TrackLyrics(unsynced: "la la", synced: [SyncedLyricLine(timestamp: 1.5, text: "la")])
        let added = try await folder.addSong("One", artwork: Data("picture".utf8), lyrics: lyrics, to: vault)

        let track = try #require(try await vault.tracks().first)
        #expect(track == added)
        #expect(track.title == "One")
        #expect(track.artist == SongMetadata.unknownArtist)
        #expect(track.fileExtension == "mp3")
        #expect(track.hasLyrics)
        #expect(try await vault.lyrics(of: track.id) == lyrics)
        #expect(try await vault.engine.read(track.audio) == Data("One".utf8))
        #expect(try await vault.engine.read(#require(track.artwork)) == Data("picture".utf8))
    }

    @Test func trackID_isTheContentsNotThePath() throws {
        let folder = try TestFolder()
        let one = try folder.file("a/one.mp3", Data("same".utf8)), two = try folder.file("b/two.mp3", Data("same".utf8))
        let other = try folder.file("a/other.mp3", Data("other".utf8))
        #expect(try MusicVault.trackID(forFileAt: one) == MusicVault.trackID(forFileAt: two))
        #expect(try MusicVault.trackID(forFileAt: one) != MusicVault.trackID(forFileAt: other))
    }

    @Test func songsOfOneImportShareArtwork() async throws {
        let folder = try TestFolder(), vault = try folder.vault(), shared = SharedArtwork(), picture = Data("picture".utf8)
        let one = try await folder.addSong("One", artwork: picture, to: vault, sharing: shared)
        let two = try await folder.addSong("Two", artwork: picture, to: vault, sharing: shared)
        let three = try await folder.addSong("Three", artwork: Data("another".utf8), to: vault, sharing: shared)
        #expect(one.artwork != nil)
        #expect(one.artwork == two.artwork)
        #expect(one.artwork != three.artwork)

        // It stays for the other song.
        try await vault.deleteSongs([one.id])
        #expect(try await vault.engine.read(#require(two.artwork)) == picture)
    }

    @Test func deleteSongs_takesThemOutOfPlaylists() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let one = try await folder.addSong("One", to: vault), two = try await folder.addSong("Two", to: vault)
        let playlist = try await makePlaylist([one.id, two.id, one.id], in: vault)

        try await vault.deleteSongs([one.id])

        #expect(try await vault.tracks() == [two])
        #expect(try await vault.playlist(playlist.id)?.entries.map(\.track) == [two.id])
    }

    @Test func addSong_bringsADeletedSongBack() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let track = try await folder.addSong("One", to: vault)
        try await vault.deleteSongs([track.id])
        #expect(try await vault.track(track.id) == nil)

        let again = try await folder.addSong("One", to: vault)
        #expect(again.id == track.id)
        #expect(try await vault.engine.read(again.audio) == Data("One".utf8))
    }

    // MARK: - Playlists

    @Test func playlist_keepsOrderAndRepeatedSongs() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let ids = [try id(1), try id(2), try id(1)]
        var playlist = try await makePlaylist(ids, in: vault)
        #expect(try await vault.playlist(playlist.id) == playlist)

        let more = playlist.newEntries(for: [try id(3)])
        try await vault.add(more, to: playlist.id)
        playlist.add(more)
        let positions = playlist.positions(moving: [3], to: 0)
        try await vault.setPositions(positions, in: playlist.id)
        playlist.setPositions(positions)
        let first = try #require(playlist.entries.dropFirst().first)
        try await vault.remove([first.id], from: playlist.id)

        #expect(try await vault.playlist(playlist.id)?.entries.map(\.track) == [try id(3), try id(2), try id(1)])
    }

    @Test func importedPlaylists_areTheirSources() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        try await vault.create(Playlist(id: try #require(.random(kind: Playlist.kind)), name: "Mix"), source: "sub/Mix.m3u")
        try await makePlaylist([], in: vault)
        #expect(try await vault.importedPlaylists() == ["sub/Mix.m3u"])
    }

    // MARK: - Two devices

    @Test func anotherDeviceGetsSongsAndPlaylists() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        let track = try await folder.addSong("One", artwork: Data("picture".utf8), to: phone)
        let playlist = try await makePlaylist([track.id], in: phone)
        try await phone.engine.start(savedCode: RecoveryCode())
        try await phone.engine.uploadBlobs()

        try await pair(pad, with: phone)
        try await pad.engine.sync()

        #expect(try await pad.tracks() == [track])
        #expect(try await pad.playlists() == [playlist])
        #expect(!pad.engine.isOnDevice(track.audio))
        try await pad.engine.download(track.audio)
        #expect(try await pad.engine.read(track.audio) == Data("One".utf8))
    }

    @Test func sameFileImportedOnTwoDevicesIsOneSong() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        try await folder.addSong("One", to: phone)
        try await folder.addSong("One", to: pad)
        try await phone.engine.start(savedCode: RecoveryCode())
        try await pair(pad, with: phone)
        try await syncAll([pad, phone, pad])

        let onPhone = try await phone.tracks(), onPad = try await pad.tracks()
        #expect(onPhone.count == 1)
        #expect(onPhone == onPad)
    }

    @Test func editsToOnePlaylistOnTwoDevicesMerge() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        let playlist = try await makePlaylist([try id(1), try id(2), try id(3)], in: phone)
        try await phone.engine.start(savedCode: RecoveryCode())
        try await pair(pad, with: phone)
        try await pad.engine.sync()

        // One moves the last song to the front, the other adds one and
        // removes the second.
        try await phone.setPositions(playlist.positions(moving: [2], to: 0), in: playlist.id)
        try await pad.add(playlist.newEntries(for: [try id(4)]), to: playlist.id)
        try await pad.remove([playlist.entries[1].id], from: playlist.id)
        try await syncAll([phone, pad, phone])

        let expected = [try id(3), try id(1), try id(4)]
        #expect(try await phone.playlist(playlist.id)?.entries.map(\.track) == expected)
        #expect(try await pad.playlist(playlist.id)?.entries.map(\.track) == expected)
    }

    // MARK: - Helpers

    private func id(_ number: Int) throws -> EntityID {
        try #require(EntityID(kind: Track.kind, name: "\(number)"))
    }

    @discardableResult
    private func makePlaylist(_ tracks: [EntityID], in vault: MusicVault) async throws -> Playlist {
        var playlist = Playlist(id: try #require(.random(kind: Playlist.kind)), name: "Mix")
        playlist.add(playlist.newEntries(for: tracks))
        try await vault.create(playlist)
        return playlist
    }

    private func syncAll(_ vaults: [MusicVault]) async throws {
        for vault in vaults { try await vault.engine.sync() }
    }
}
