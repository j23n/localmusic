import Foundation
import SyncKit
import SyncKitUI
import Testing
@testable import LocalMusic

@MainActor
struct LibraryStoreTests {

    // MARK: - searchTracks(query:limit:)

    @Test func searchTracks_emptyQueryReturnsAll() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "Alpha"),
            Fixtures.track(title: "Beta")
        ])

        #expect(store.searchTracks(query: "").count == 2)
    }

    @Test func searchTracks_emptyQueryRespectsLimit() async {
        let store = LibraryStore()
        await store._testSeedTracks(Fixtures.tracks(10))

        #expect(store.searchTracks(query: "", limit: 3).count == 3)
    }

    @Test func searchTracks_matchesTitleArtistAlbumCaseInsensitively() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "Hello World", artist: "Anyone", album: "X"),
            Fixtures.track(title: "Other",       artist: "WORLDLY", album: "X"),
            Fixtures.track(title: "Other",       artist: "Anyone", album: "Earth"),
            Fixtures.track(title: "Skip",        artist: "Skip",   album: "Skip")
        ])

        #expect(store.searchTracks(query: "world").count == 2)
        #expect(store.searchTracks(query: "EARTH").count == 1)
        #expect(store.searchTracks(query: "nope").count == 0)
    }

    @Test func searchTracks_limitHonoredOnMatches() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "Match A"),
            Fixtures.track(title: "Match B"),
            Fixtures.track(title: "Match C")
        ])

        #expect(store.searchTracks(query: "match", limit: 2).count == 2)
    }

    // MARK: - Sort

    @Test func sort_byTitle() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "Charlie"),
            Fixtures.track(title: "alpha"),
            Fixtures.track(title: "Bravo")
        ])
        store.sortOption = .title
        await store._testWaitForApply()

        #expect(store.displayTracks.map(\.title) == ["alpha", "Bravo", "Charlie"])
    }

    @Test func sort_byArtistFallsBackToTitle() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "Z", artist: "Same"),
            Fixtures.track(title: "A", artist: "Same"),
            Fixtures.track(title: "M", artist: "Other")
        ])
        store.sortOption = .artist
        await store._testWaitForApply()

        let titles = store.displayTracks.map(\.title)
        // "Other" comes before "Same" (case-insensitive); within "Same",
        // titles are A, Z.
        #expect(titles == ["M", "A", "Z"])
    }

    @Test func sort_byDuration() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "Long",   duration: 600),
            Fixtures.track(title: "Short",  duration: 30),
            Fixtures.track(title: "Medium", duration: 200)
        ])
        store.sortOption = .duration
        await store._testWaitForApply()

        #expect(store.displayTracks.map(\.title) == ["Short", "Medium", "Long"])
    }

    // MARK: - Sectioning

    @Test func sections_byFirstLetterUppercased() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "alpha"),
            Fixtures.track(title: "Apple"),
            Fixtures.track(title: "banana")
        ])
        store.sortOption = .title
        await store._testWaitForApply()

        #expect(store.sections.map(\.title) == ["A", "B"])
        #expect(store.sections[0].tracks.count == 2)
    }

    @Test func sections_nonLetterStartsBucketIntoHash() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "1999"),
            Fixtures.track(title: "!Bang"),
            Fixtures.track(title: "Apple")
        ])
        store.sortOption = .title
        await store._testWaitForApply()

        let titles = store.sections.map(\.title)
        #expect(titles.contains("#"))
        #expect(titles.contains("A"))
    }

    @Test func sections_byDuration_bucketsBoundaries() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "tiny",   duration: 30),
            Fixtures.track(title: "edge1",  duration: 60),       // 1–3 min
            Fixtures.track(title: "edge2",  duration: 179.999),  // 1–3 min
            Fixtures.track(title: "edge3",  duration: 180),      // 3–5 min
            Fixtures.track(title: "huge",   duration: 700)
        ])
        store.sortOption = .duration
        await store._testWaitForApply()

        let titles = store.sections.map(\.title)
        #expect(titles == ["Under 1 min", "1\u{2013}3 min", "3\u{2013}5 min", "10+ min"])
    }

    // MARK: - Search through the pipeline

    @Test func search_filtersDisplayTracks() async {
        let store = LibraryStore()
        await store._testSeedTracks([
            Fixtures.track(title: "Hello"),
            Fixtures.track(title: "Goodbye")
        ])
        store.searchText = "hello"
        await store._testWaitForApply()

        #expect(store.displayTracks.map(\.title) == ["Hello"])
    }

    // MARK: - Opening

    @Test func open_showsWhatIsSaved() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let track = try await folder.addSong("One", to: vault)
        let store = LibraryStore()
        #expect(!store.status.isReady)
        await store.open { vault }
        #expect(store.status.isReady)
        #expect(store.tracks == [track])
        #expect(store.track(track.id) == track)
    }

    @Test func open_canBeTriedAgain() async throws {
        let folder = try TestFolder(), store = LibraryStore()
        await store.open { throw SyncError.unreadableCopy }
        guard case .failed(SyncError.unreadableCopy) = store.status else {
            Issue.record("It says \(store.status)")
            return
        }
        let vault = try folder.vault()
        await store.open { vault }
        #expect(store.status.isReady)
    }

    @Test func open_twiceAtOnceMakesOneVault() async throws {
        let folder = try TestFolder(), store = LibraryStore(), count = Protected(0)
        let open: @MainActor () async -> Bool = {
            await store.open {
                count.withLock { $0 += 1 }
                return try folder.vault()
            }
        }
        async let first = open()
        async let second = open()
        let opened = await [first, second]
        #expect(opened.filter { $0 }.count == 1)
        #expect(count.withLock { $0 } == 1)
        #expect(store.status.isReady)
    }

    // MARK: - Playlists

    @Test func createPlaylist_emptyNameReturnsNil() async throws {
        let folder = try TestFolder(), store = try await openStore(folder)
        #expect(store.createPlaylist(name: "") == nil)
        #expect(store.createPlaylist(name: "   ") == nil)
    }

    @Test func createPlaylist_sortsCaseInsensitivelyAndSaves() async throws {
        let folder = try TestFolder(), store = try await openStore(folder)
        for name in ["zeta", " Alpha ", "beta"] { store.createPlaylist(name: name) }
        #expect(store.playlists.map(\.name) == ["Alpha", "beta", "zeta"])
        try await expectSaved(store)
    }

    @Test func deletePlaylists_removesThemHereAndSaved() async throws {
        let folder = try TestFolder(), store = try await openStore(folder)
        store.createPlaylist(name: "Mix1")
        store.createPlaylist(name: "Mix2")
        store.deletePlaylists(at: [0])
        #expect(store.playlists.map(\.name) == ["Mix2"])
        try await expectSaved(store)
    }

    @Test func playlistEdits_showAtOnceAndAreSavedInOrder() async throws {
        let folder = try TestFolder(), store = try await openStore(folder, songs: ["a", "b", "c"])
        let ids = store.tracks.sorted { $0.title < $1.title }.map(\.id)
        let playlist = try #require(store.createPlaylist(name: "Mix")).id
        store.add(ids + [ids[0]], to: playlist)
        store.moveEntries(from: [2], to: 0, in: playlist)
        let second = try #require(store.playlist(playlist)?.entries[1].id)
        store.removeEntries([second], from: playlist)

        #expect(store.playlist(playlist)?.entries.map(\.track) == [ids[2], ids[1], ids[0]])
        try await expectSaved(store)
    }

    @Test func deleteSongs_removesThemFromPlaylists() async throws {
        let folder = try TestFolder(), store = try await openStore(folder, songs: ["a", "b"])
        let gone = try #require(store.tracks.first).id, playlist = try #require(store.createPlaylist(name: "Mix")).id
        store.add(store.tracks.map(\.id), to: playlist)
        store.deleteSongs([gone])

        #expect(store.tracks.count == 1)
        #expect(store.playlist(playlist)?.entries.count == 1)
        try await expectSaved(store)
    }

    @Test func edits_askForASync() async throws {
        let folder = try TestFolder(), store = try await openStore(folder)
        var count = 0
        store.onEdit = { count += 1 }
        store.createPlaylist(name: "Mix")
        await store._testWaitForEdits()
        #expect(count == 1)
    }

    @Test func failedEdit_showsWhatIsSavedAgain() async throws {
        let folder = try TestFolder(), store = try await openStore(folder)
        let playlist = try #require(store.createPlaylist(name: "Mix")).id
        await store._testWaitForEdits()
        // As if another device had deleted it a moment ago.
        try await store.vault?.deletePlaylist(playlist)
        store.add([try #require(EntityID(kind: Track.kind, name: "1"))], to: playlist)
        await store._testWaitForEdits()

        #expect(store.errorMessage == SyncText.localMusic.text(for: SyncError.deleted(playlist)))
        for _ in 0..<200 where !store.playlists.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.playlists.isEmpty)
    }

    @Test func apply_readsOnlyWhatChanged() async throws {
        let folder = try TestFolder(), store = try await openStore(folder, songs: ["a", "b"])
        let vault = try #require(store.vault), a = try #require(store.tracks.first { $0.title == "a" })
        let c = try await folder.addSong("c", to: vault)
        try await vault.deleteSongs([a.id])
        try await store.apply([a.id, c.id])
        #expect(Set(store.tracks.map(\.title)) == ["b", "c"])
    }

    // MARK: - Helpers

    private func openStore(_ folder: TestFolder, songs: [String] = []) async throws -> LibraryStore {
        let vault = try folder.vault(), store = LibraryStore()
        for song in songs { try await folder.addSong(song, to: vault) }
        await store.open { vault }
        return store
    }

    private func expectSaved(_ store: LibraryStore) async throws {
        await store._testWaitForEdits()
        #expect(store.errorMessage == nil)
        let vault = try #require(store.vault)
        #expect(try await Set(vault.playlists()) == Set(store.playlists))
        #expect(try await Set(vault.tracks()) == Set(store.tracks))
    }
}
