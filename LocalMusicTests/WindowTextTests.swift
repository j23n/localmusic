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
struct SidebarStatusTests {

    private static let upToDate = SidebarStatus("Up to date", "Synced just now", .done)

    private func status(_ change: (inout SidebarStatus.Input) -> Void) -> SidebarStatus {
        var input = SidebarStatus.Input()
        input.sync = Self.upToDate
        change(&input)
        return SidebarStatus(input)
    }

    @Test func off() {
        #expect(status { $0.sync = nil } == SidebarStatus("Only on \(Device.this)", "Sync is off", .off))
    }

    @Test func on() {
        #expect(status { _ in } == Self.upToDate)
    }

    @Test func importComesBeforeEverything() {
        let status = status {
            $0.isImporting = true
            $0.importProgress = .init(completed: 2, total: 12)
            $0.questions = 1
        }
        #expect(status == SidebarStatus("Importing", "2 of 12 songs", .busy))
    }

    /// Also on a device that another one removed, where sync is off.
    @Test(arguments: [true, false])
    func questionsComeBeforeTheRest(isOn: Bool) {
        #expect(status { ($0.sync, $0.questions) = (isOn ? Self.upToDate : nil, 1) }.kind == .trouble)
    }
}
