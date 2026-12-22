import Foundation
import SyncKit
import Testing
@testable import LocalMusic

struct PlaylistTests {

    @Test(arguments: [
        ([0], 3, "bcad"), ([3], 0, "dabc"), ([1], 4, "acdb"), ([0, 2], 4, "bdac"), ([1, 3], 1, "abdc"), ([2], 2, "abcd")
    ] as [([Int], Int, String)])
    func positions_moveAsOnMoveSays(offsets: [Int], destination: Int, expected: String) throws {
        var playlist = try playlist([1, 2, 3, 4])
        playlist.setPositions(playlist.positions(moving: IndexSet(offsets), to: destination))
        #expect(names(playlist) == expected)
    }

    @Test func positions_changeOnlyWhatMoved() throws {
        let playlist = try playlist([1, 2, 3, 4])
        #expect(playlist.positions(moving: [0], to: 3).keys.sorted() == ["a"])
        #expect(playlist.positions(moving: [], to: 3).isEmpty)
    }

    @Test func positions_numberAllWhenNoneAreLeft() throws {
        // Two devices added a song at the same place.
        var playlist = try playlist([1, 1, 2])
        playlist.setPositions(playlist.positions(moving: [2], to: 1))
        #expect(names(playlist) == "acb")
        #expect(playlist.entries.map(\.position) == [1, 2, 3])
    }

    @Test func positions_keepWorkingAfterManyMovesToOnePlace() throws {
        var playlist = try playlist([1, 2, 3, 4])
        for _ in 0..<500 {
            let expected = playlist.entries.map(\.id)
            playlist.setPositions(playlist.positions(moving: [3], to: 1))
            #expect(playlist.entries.map(\.id) == [expected[0], expected[3], expected[1], expected[2]])
        }
    }

    private func playlist(_ positions: [Double]) throws -> Playlist {
        let track = try #require(EntityID(kind: Track.kind, name: "1")), id = try #require(EntityID(kind: Playlist.kind, name: "1"))
        return Playlist(id: id, name: "Mix", entries: zip("abcd", positions).map { .init(id: String($0), track: track, position: $1) })
    }

    private func names(_ playlist: Playlist) -> String { playlist.entries.map(\.id).joined() }
}
