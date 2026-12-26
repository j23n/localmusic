import Foundation
import Testing
@testable import LocalMusic

/// Folders the person picks, and copies for the share sheet.
struct FolderTests {

    @Test func bookmark_remembersAFolder() throws {
        let folder = try TestFolder(), suite = "LocalMusicTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let bookmark = FolderBookmark(key: "folder", userDefaults: defaults)
        #expect(bookmark.load() == nil)
        #expect(bookmark.save(folder.url))
        #expect(bookmark.load()?.resolvingSymlinksInPath().path == folder.url.resolvingSymlinksInPath().path)
        #expect(bookmark.isSaved)
        bookmark.remove()
        #expect(!bookmark.isSaved && bookmark.load() == nil)
    }

    @Test func sharedSong_hasASafeName() {
        var track = Fixtures.track(title: "../AC/DC: Live")
        #expect(SharedSong.fileName(for: track) == "-AC-DC- Live.mp3")
        track.title = "  "
        #expect(SharedSong.fileName(for: track) == "Song.mp3")
    }
}
