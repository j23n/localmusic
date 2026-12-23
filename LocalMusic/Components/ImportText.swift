import Foundation

/// What the app says about an import.
enum ImportText {
    static func progress(_ progress: FolderImporter.Progress?) -> String {
        guard let progress, progress.total > 0 else { return "Looking for songs…" }
        return "Importing \(progress.completed) of \(progress.total)…"
    }

    static func summary(_ summary: FolderImporter.Summary) -> String {
        var parts: [String] = []
        if summary.added > 0 { parts.append("\(count(summary.added, "song")) added") }
        if summary.alreadyThere > 0 { parts.append("\(summary.alreadyThere) already in the library") }
        if summary.playlists > 0 { parts.append("\(count(summary.playlists, "playlist")) added") }
        if summary.missingInPlaylists > 0 { parts.append("\(count(summary.missingInPlaylists, "playlist entry", "playlist entries")) without a file left out") }
        if summary.failed > 0 { parts.append("\(count(summary.failed, "file")) couldn't be read") }
        return parts.isEmpty ? "No audio files found." : parts.joined(separator: ", ") + "."
    }

    private static func count(_ number: Int, _ one: String, _ many: String? = nil) -> String {
        "\(number) \(number == 1 ? one : many ?? one + "s")"
    }
}
