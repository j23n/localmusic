import SyncKit
import Testing
@testable import LocalMusic

struct MacTextTests {

    @Test func time_hasHoursOnlyWhenNeeded() {
        #expect(MacText.time(187) == "3:07")
        #expect(MacText.time(3765) == "1:02:45")
        #expect(MacText.time(0) == "0:00")
        #expect(MacText.time(-3) == "0:00")
        #expect(MacText.time(.nan) == "0:00")
    }

    @Test func playlistSummary_namesOnlyWhatThereIs() {
        #expect(MacText.playlistSummary(tracks: 1, elsewhere: 0, missing: 0) == "1 track")
        #expect(MacText.playlistSummary(tracks: 8, elsewhere: 2, missing: 1) == "8 tracks, 2 not on this Mac, 1 missing")
    }

    @Test func deleteMessage_saysFromWhere() {
        let tracks = Fixtures.tracks(2)
        #expect(MacText.deleteMessage(tracks, phase: .off, devices: 0).contains("from this Mac and"))
        #expect(MacText.deleteMessage(tracks, phase: .on, devices: 3).contains("from all 3 devices and"))
        #expect(MacText.deleteTitle(tracks) == "Delete 2 songs?")
        #expect(MacText.deleteTitle([tracks[0]]) == "Delete “T0”?")
    }

    @Test func failedExport_listsTheFirstFive() {
        let text = ExportText.failed((1...7).map { "S\($0)" })
        #expect(text.contains("“S5” and 2 more"))
        #expect(!text.contains("S6"))
    }
}

struct SidebarStatusTests {

    private func status(_ change: (inout SidebarStatus.Input) -> Void) -> SidebarStatus {
        var input = SidebarStatus.Input()
        input.phase = .on
        input.devices = 3
        change(&input)
        return SidebarStatus(input)
    }

    @Test func off() {
        #expect(status { $0.phase = .off } == SidebarStatus("Only on this Mac", "Sync is off", .off))
    }

    @Test func synced() {
        #expect(status { _ in } == SidebarStatus("Synced", "3 devices", .done))
    }

    @Test func importComesBeforeEverything() {
        let status = status {
            $0.isImporting = true
            $0.importProgress = .init(completed: 2, total: 12)
            $0.problem = "x"
        }
        #expect(status == SidebarStatus("Importing", "2 of 12 songs", .busy))
    }

    @Test func troubleComesBeforeTransfers() {
        #expect(status { ($0.problem, $0.downloadsLeft) = ("x", 4) }.kind == .trouble)
        #expect(status { ($0.warnings, $0.downloadsLeft) = (1, 4) }.kind == .trouble)
        #expect(status { ($0.uploadsLeft, $0.downloadsLeft) = (1, 4) } == SidebarStatus("Downloading", "4 files left", .busy))
    }
}
