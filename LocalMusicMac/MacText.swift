import Foundation
import SyncKit

/// Numbers and times as the Mac app shows them.
enum MacText {
    static func count(_ number: Int, _ one: String) -> String {
        "\(number.formatted()) \(number == 1 ? one : one + "s")"
    }

    /// Such as `3:07` or `1:02:45`.
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds), hours = total / 3600
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Such as `8 tracks, 2 not on this Mac`.
    static func playlistSummary(tracks: Int, elsewhere: Int, missing: Int) -> String {
        var parts = [count(tracks, "track")]
        if elsewhere > 0 { parts.append("\(elsewhere) not on this Mac") }
        if missing > 0 { parts.append("\(missing) missing") }
        return parts.joined(separator: ", ")
    }

    static func deleteTitle(_ tracks: [Track]) -> String {
        if tracks.count == 1, let track = tracks.first { return "Delete “\(track.title)”?" }
        return "Delete \(tracks.count) songs?"
    }

    static func deleteMessage(_ tracks: [Track], phase: SyncEngine.Phase, devices: Int) -> String {
        let them = tracks.count == 1 ? "It's" : "They're"
        let place = phase == .off || devices < 2 ? "this Mac" : "all \(devices) devices"
        return "\(them) removed from \(place) and from every playlist. Files outside LocalMusic aren't touched."
    }
}

enum ExportText {
    static func failed(_ titles: [String]) -> String {
        let shown = titles.prefix(5).map { "“\($0)”" }.joined(separator: ", ")
        let rest = titles.count > 5 ? " and \(titles.count - 5) more" : ""
        return "\(MacText.count(titles.count, "song")) couldn't be exported: \(shown)\(rest). "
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
    init(_ input: Input) {
        if input.isImporting {
            let progress = input.importProgress.map { "\($0.completed) of \(MacText.count($0.total, "song"))" }
            self.init("Importing", progress ?? "Looking for songs…", .busy)
        } else if let progress = input.exportProgress {
            self.init("Exporting", "\(progress.completed) of \(MacText.count(progress.total, "song"))", .busy)
        } else {
            switch input.phase {
            case .off: self.init("Only on this Mac", "Sync is off", .off)
            case .removed: self.init("Sync has stopped", "This Mac was removed", .trouble)
            case .catchingUp: self.init("Getting your library", "This can take a while", .busy)
            case .on:
                if input.warnings > 0 {
                    self.init("Sync needs attention", "Open Settings to see why", .trouble)
                } else if input.problem != nil {
                    self.init("Not syncing", "Open Settings to see why", .trouble)
                } else if input.downloadsLeft > 0 {
                    self.init("Downloading", MacText.count(input.downloadsLeft, "file") + " left", .busy)
                } else if input.uploadsLeft > 0 {
                    self.init("Uploading", MacText.count(input.uploadsLeft, "file") + " left", .busy)
                } else {
                    self.init(input.isSyncing ? "Syncing…" : "Synced", MacText.count(input.devices, "device"), input.isSyncing ? .busy : .done)
                }
            }
        }
    }
}
