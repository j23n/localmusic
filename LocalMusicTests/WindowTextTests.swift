import Testing
@testable import LocalMusic

@MainActor
struct WindowTextTests {

    @Test func playlistSummary_namesOnlyWhatThereIs() {
        #expect(WindowText.playlistSummary(tracks: 1, elsewhere: 0, missing: 0) == "1 track")
        #expect(WindowText.playlistSummary(tracks: 8, elsewhere: 2, missing: 1) == "8 tracks, 2 not on \(Device.this), 1 missing")
    }

    @Test func deleteMessage_saysFromWhere() {
        let tracks = Fixtures.tracks(2)
        #expect(WindowText.deleteMessage(tracks, isSynced: false).contains("from \(Device.this) and"))
        #expect(WindowText.deleteMessage(tracks, isSynced: true).contains("from all your devices and"))
        #expect(WindowText.deleteTitle(tracks) == "Delete 2 songs?")
        #expect(WindowText.deleteTitle([tracks[0]]) == "Delete “T0”?")
    }

    @Test func failedExport_listsTheFirstFive() {
        let text = ExportText.failed((1...7).map { "S\($0)" })
        #expect(text.contains("“S5” and 2 more"))
        #expect(!text.contains("S6"))
    }
}

@MainActor
struct TransferStatusTests {
    @Test func neither_leavesTheRowToSync() {
        #expect(TransferStatus(importProgress: nil, isImporting: false, exportProgress: nil) == nil)
    }

    @Test func importing_countsSongs() {
        #expect(TransferStatus(importProgress: nil, isImporting: true, exportProgress: nil)?.detail == "Looking for songs…")
        let status = TransferStatus(importProgress: .init(completed: 2, total: 12), isImporting: true, exportProgress: .init(completed: 1, total: 1))
        #expect(status?.title == "Importing")
        #expect(status?.detail == "2 of 12 songs")
    }

    @Test func exporting_countsSongs() {
        let status = TransferStatus(importProgress: nil, isImporting: false, exportProgress: .init(completed: 0, total: 1))
        #expect(status?.title == "Exporting")
        #expect(status?.detail == "0 of 1 song")
    }
}
