import Foundation

/// Texts with numbers.
@MainActor
enum WindowText {
    static func count(_ number: Int, _ one: String) -> String {
        "\(number.formatted()) \(number == 1 ? one : one + "s")"
    }

    /// Such as `8 tracks, 2 not on this Mac`.
    static func playlistSummary(tracks: Int, elsewhere: Int, missing: Int) -> String {
        var parts = [count(tracks, "track")]
        if elsewhere > 0 { parts.append("\(elsewhere) not on \(Device.this)") }
        if missing > 0 { parts.append("\(missing) missing") }
        return parts.joined(separator: ", ")
    }

    #if os(macOS)
    /// What Settings › Library says about copying purchases.
    static func purchases(_ purchases: PurchaseStore) -> String {
        guard purchases.isOn else { return "Songs you buy there appear in LocalMusic by themselves." }
        if purchases.isFolderMissing { return "The folder can't be opened. Connect its disk, or choose the folder again." }
        guard let folder = purchases.folder?.lastPathComponent else { return "Looking for purchases…" }
        if !purchases.copied.isEmpty { return "\(count(purchases.copied.count, "song")) copied from “\(folder)”. New ones follow while LocalMusic is open." }
        return purchases.hasLooked ? "No purchases in “\(folder)” yet. New ones are copied while LocalMusic is open." : "Looking for purchases in “\(folder)”…"
    }
    #endif

    static func deleteTitle(_ tracks: [Track]) -> String {
        if tracks.count == 1, let track = tracks.first { return "Delete “\(track.title)”?" }
        return "Delete \(tracks.count) songs?"
    }

    static func deleteMessage(_ tracks: [Track], isSynced: Bool) -> String {
        let them = tracks.count == 1 ? "It's" : "They're"
        let place = isSynced ? "all your devices" : Device.this
        return "\(them) removed from \(place) and from every playlist. Files outside LocalMusic aren't touched."
    }
}

@MainActor
enum ExportText {
    static func summary(_ summary: LibraryExporter.Summary) -> String {
        var parts = [WindowText.count(summary.songs, "song")]
        if summary.playlists > 0 { parts.append(WindowText.count(summary.playlists, "playlist")) }
        return "\(parts.joined(separator: " and ")) copied to “\(summary.folder.lastPathComponent)”."
    }

    static func failed(_ titles: [String]) -> String {
        let shown = titles.prefix(5).map { "“\($0)”" }.joined(separator: ", ")
        let rest = titles.count > 5 ? " and \(titles.count - 5) more" : ""
        return "\(WindowText.count(titles.count, "song")) couldn't be exported: \(shown)\(rest). "
            + "They may still be on their way from another device."
    }
}

/// The two lines about sync at the bottom of the sidebar.
struct SidebarStatus: Equatable {
    enum Kind { case off, busy, done, waiting, trouble }

    var title: String
    var detail: String
    var kind: Kind

    init(_ title: String, _ detail: String, _ kind: Kind) {
        (self.title, self.detail, self.kind) = (title, detail, kind)
    }

    struct Input {
        var importProgress: FolderImporter.Progress?
        var isImporting = false
        var exportProgress: LibraryExporter.Progress?
        /// What SyncKit says about sync. `nil` while it's off.
        var sync: SidebarStatus?
        /// How many things in Settings › Sync need the person.
        var questions = 0
    }

    /// What matters most right now.
    @MainActor
    init(_ input: Input) {
        if input.isImporting {
            let progress = input.importProgress.map { "\($0.completed) of \(WindowText.count($0.total, "song"))" }
            self.init("Importing", progress ?? "Looking for songs…", .busy)
        } else if let progress = input.exportProgress {
            self.init("Exporting", "\(progress.completed) of \(WindowText.count(progress.total, "song"))", .busy)
        } else if input.questions > 0 {
            self.init("Sync needs attention", "Open Settings to see why", .trouble)
        } else if let sync = input.sync {
            self = sync
        } else {
            self.init("Only on \(Device.this)", "Sync is off", .off)
        }
    }
}
