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

    @Test(arguments: [true, false]) func oldCrashReports_goOnlyIfTheyWereOn(wasOn: Bool) throws {
        let folder = try TestFolder(), suite = "LocalMusicTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(wasOn, forKey: "crashReportingEnabled")
        let report = folder.url.appendingPathComponent("crashes/last-crash.json")
        let log = folder.url.appendingPathComponent("logs/recent.txt")
        let other = folder.url.appendingPathComponent("logs/other.txt")
        for file in [report, log, other] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("text".utf8).write(to: file)
        }

        LibraryFolder.removeOldCrashReports(in: folder.url, defaults)

        #expect(FileManager.default.fileExists(atPath: report.deletingLastPathComponent().path) == !wasOn)
        #expect(FileManager.default.fileExists(atPath: log.path) == !wasOn)
        #expect(FileManager.default.fileExists(atPath: other.path))
        #expect(defaults.object(forKey: "crashReportingEnabled") == nil)
    }
}
