import Foundation
import SyncKit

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

    static func deleteTitle(_ tracks: [Track]) -> String {
        if tracks.count == 1, let track = tracks.first { return "Delete “\(track.title)”?" }
        return "Delete \(tracks.count) songs?"
    }

    static func deleteMessage(_ tracks: [Track], phase: SyncEngine.Phase, devices: Int) -> String {
        let them = tracks.count == 1 ? "It's" : "They're"
        let place = phase == .off || devices < 2 ? Device.this : "all \(devices) devices"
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
    enum Kind { case off, busy, done, trouble }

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
        var phase = SyncEngine.Phase.off
        var isSyncing = false
        var devices = 0
        var warnings = 0
        var problem: String?
        var uploadsLeft = 0
        var downloadsLeft = 0
    }

    /// What matters most right now.
    @MainActor
    init(_ input: Input) {
        if input.isImporting {
            let progress = input.importProgress.map { "\($0.completed) of \(WindowText.count($0.total, "song"))" }
            self.init("Importing", progress ?? "Looking for songs…", .busy)
        } else if let progress = input.exportProgress {
            self.init("Exporting", "\(progress.completed) of \(WindowText.count(progress.total, "song"))", .busy)
        } else {
            switch input.phase {
            case .off: self.init("Only on \(Device.this)", "Sync is off", .off)
            case .removed: self.init("Sync has stopped", "Another device removed it", .trouble)
            case .catchingUp: self.init("Getting your library", "This can take a while", .busy)
            case .on:
                if input.warnings > 0 {
                    self.init("Sync needs attention", "Open Settings to see why", .trouble)
                } else if input.problem != nil {
                    self.init("Not syncing", "Open Settings to see why", .trouble)
                } else if input.downloadsLeft > 0 {
                    self.init("Downloading", WindowText.count(input.downloadsLeft, "file") + " left", .busy)
                } else if input.uploadsLeft > 0 {
                    self.init("Uploading", WindowText.count(input.uploadsLeft, "file") + " left", .busy)
                } else {
                    self.init(input.isSyncing ? "Syncing…" : "Synced", WindowText.count(input.devices, "device"), input.isSyncing ? .busy : .done)
                }
            }
        }
    }
}
