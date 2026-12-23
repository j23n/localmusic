import Foundation
import SyncKit
import Testing
@testable import LocalMusic

@MainActor
struct PlaylistDropTests {

    /// A library with songs A to D and a playlist of A, B and C.
    private func library(_ folder: TestFolder) async throws -> (LibraryStore, [Track], EntityID) {
        let vault = try folder.vault(), library = LibraryStore()
        var tracks: [Track] = []
        for title in ["A", "B", "C", "D"] { tracks.append(try await folder.addSong(title, to: vault)) }
        await library.open { vault }
        let playlist = try #require(library.createPlaylist(name: "Mix"))
        library.add(tracks.prefix(3).map(\.id), to: playlist.id)
        return (library, tracks, playlist.id)
    }

    private func titles(_ library: LibraryStore, _ id: EntityID) -> [String] {
        library.playlist(id)?.entries.compactMap { library.track($0.track)?.title } ?? []
    }

    @Test func aSongOfThePlaylistMoves() async throws {
        let folder = try TestFolder(), (library, _, id) = try await library(folder)
        let playlist = try #require(library.playlist(id)), entries = playlist.entries
        let song = DraggedSong(track: entries[2].track, entry: entries[2].id)
        PlaylistDrop([song], at: entries[0].id, in: playlist).apply(to: library, id)
        #expect(titles(library, id) == ["C", "A", "B"])
    }

    @Test func aSongFromTheLibraryGoesWhereItWasDropped() async throws {
        let folder = try TestFolder(), (library, tracks, id) = try await library(folder)
        let playlist = try #require(library.playlist(id))
        PlaylistDrop([DraggedSong(track: tracks[3].id)], at: playlist.entries[1].id, in: playlist).apply(to: library, id)
        #expect(titles(library, id) == ["A", "D", "B", "C"])
    }

    @Test func belowTheLastSongIsTheEnd() async throws {
        let folder = try TestFolder(), (library, tracks, id) = try await library(folder)
        let playlist = try #require(library.playlist(id)), first = playlist.entries[0]
        PlaylistDrop([DraggedSong(track: first.track, entry: first.id), DraggedSong(track: tracks[3].id)], at: nil, in: playlist)
            .apply(to: library, id)
        #expect(titles(library, id) == ["B", "C", "A", "D"])
    }

    @Test func aSongOfAnotherPlaylistIsAdded() async throws {
        let folder = try TestFolder(), (library, tracks, id) = try await library(folder)
        let playlist = try #require(library.playlist(id))
        let drop = PlaylistDrop([DraggedSong(track: tracks[3].id, entry: "elsewhere")], at: nil, in: playlist)
        #expect(drop.added == [tracks[3].id])
        #expect(drop.moved.isEmpty)
    }
}

@MainActor
struct LibraryPageTests {
    @Test func everyColumnSortsTheLibrary() {
        for option in LibraryStore.SortOption.allCases {
            #expect(LibraryPage.option(for: LibraryPage.comparator(for: option)) == option)
        }
    }
}
