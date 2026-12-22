import AVFoundation
import Foundation

/// A playlist file (`.m3u`, `.m3u8` or `.pls`) found in a folder.
/// `trackURLs` and `rawPaths` are parallel.
struct PlaylistFile: Sendable {
    let fileURL: URL
    let name: String
    let trackURLs: [URL]
    /// The paths as the file has them.
    let rawPaths: [String]
}

/// Reads what an import needs from a folder: audio files, their metadata and
/// playlist files. Security-scoped access to the folder must be active.
struct MetadataLoader {

    static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf", "opus"
    ]

    static let playlistExtensions: Set<String> = [
        "m3u", "m3u8", "pls"
    ]

    // MARK: - Folder Scanning

    /// Iterative walk via `contentsOfDirectory(at:)`. Returns `nil` when the
    /// *root* listing fails; nested directories that cannot be listed are
    /// skipped. An explicit stack avoids overflowing on deep trees.
    ///
    /// `contentsOfDirectory` preserves the parent URL's path prefix (critical
    /// for security-scoped access), unlike `FileManager.enumerator` which
    /// resolves symlinks and can produce `/private/var/...` paths that fall
    /// outside the security scope.
    static func collectAudioFiles(in directory: URL) -> [URL]? {
        let fm = FileManager.default
        guard let rootContents = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var results: [URL] = []
        var stack: [URL] = []
        consumeListing(rootContents, files: &results, stack: &stack, matching: supportedExtensions)
        while let current = stack.popLast() {
            if Task.isCancelled { break }
            guard let contents = try? fm.contentsOfDirectory(
                at: current,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            consumeListing(contents, files: &results, stack: &stack, matching: supportedExtensions)
        }
        return results
    }

    private static func consumeListing(_ contents: [URL],
                                       files: inout [URL],
                                       stack: inout [URL],
                                       matching extensions: Set<String>) {
        for item in contents {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            if isDir {
                stack.append(item)
            } else if extensions.contains(item.pathExtension.lowercased()) {
                files.append(item)
            }
        }
    }

    // MARK: - Single Track Metadata

    static func loadMetadata(from url: URL) async -> SongMetadata {
        let asset = AVURLAsset(url: url)
        var song = SongMetadata(title: url.deletingPathExtension().lastPathComponent)

        do {
            let durationTime = try await asset.load(.duration)
            let duration = CMTimeGetSeconds(durationTime)
            song.duration = duration.isFinite ? duration : 0
        } catch { }

        do {
            let metadata = try await asset.load(.commonMetadata)

            for item in metadata {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let value = try? await item.load(.stringValue), !value.isEmpty {
                        song.title = value
                    }
                case .commonKeyArtist:
                    if let value = try? await item.load(.stringValue), !value.isEmpty {
                        song.artist = value
                    }
                case .commonKeyAlbumName:
                    if let value = try? await item.load(.stringValue), !value.isEmpty {
                        song.album = value
                    }
                case .commonKeyArtwork:
                    if let data = try? await item.load(.dataValue), !data.isEmpty {
                        song.artwork = data
                    }
                default:
                    break
                }
            }
        } catch { }

        song.lyrics = TrackLyrics(
            unsynced: await extractUnsyncedLyrics(from: asset),
            synced: await extractSyncedLyrics(from: asset)
        )
        return song
    }

    // MARK: - Lyrics Extraction

    private static func extractUnsyncedLyrics(from asset: AVAsset) async -> String? {
        // Try iTunes metadata (©lyr)
        let iTunesFormats: [AVMetadataFormat] = [.iTunesMetadata]
        for format in iTunesFormats {
            if let items = try? await asset.loadMetadata(for: format) {
                for item in items {
                    if let key = item.identifier,
                       key == .iTunesMetadataLyrics,
                       let value = try? await item.load(.stringValue),
                       !value.isEmpty {
                        return value
                    }
                }
            }
        }

        // Try ID3 metadata (USLT)
        if let items = try? await asset.loadMetadata(for: .id3Metadata) {
            for item in items {
                if let key = item.identifier,
                   key == .id3MetadataUnsynchronizedLyric,
                   let value = try? await item.load(.stringValue),
                   !value.isEmpty {
                    return value
                }
            }
        }

        return nil
    }

    private static func extractSyncedLyrics(from asset: AVAsset) async -> [SyncedLyricLine]? {
        guard let items = try? await asset.loadMetadata(for: .id3Metadata) else { return nil }

        for item in items {
            if let key = item.identifier,
               key == .id3MetadataSynchronizedLyric,
               let data = try? await item.load(.dataValue) {
                return parseSYLT(data: data)
            }
        }
        return nil
    }

    /// Parse ID3v2 SYLT frame payload.
    /// Format: encoding(1) language(3) timestampFormat(1) contentType(1)
    ///         contentDescriptor(null-terminated) then repeated [text\0][4-byte ms timestamp]
    static func parseSYLT(data: Data) -> [SyncedLyricLine]? {
        guard data.count > 6 else { return nil }

        let encoding = data[0]
        // bytes 1-3: language (skip)
        let timestampFormat = data[4]
        // byte 5: content type (skip)

        // Skip past content descriptor (null-terminated string after the 6-byte header)
        var offset = 6
        offset = skipNullTerminatedString(in: data, from: offset, encoding: encoding)
        guard offset < data.count else { return nil }

        var lines: [SyncedLyricLine] = []

        while offset < data.count {
            // Read null-terminated text
            guard let (text, nextOffset) = readNullTerminatedString(in: data, from: offset, encoding: encoding) else {
                break
            }
            offset = nextOffset

            // Read 4-byte big-endian timestamp
            guard offset + 4 <= data.count else { break }
            let rawTimestamp = UInt32(data[offset]) << 24
                | UInt32(data[offset + 1]) << 16
                | UInt32(data[offset + 2]) << 8
                | UInt32(data[offset + 3])
            offset += 4

            let seconds: Double
            if timestampFormat == 2 {
                // Milliseconds
                seconds = Double(rawTimestamp) / 1000.0
            } else {
                // MPEG frames — treat as ms as a fallback
                seconds = Double(rawTimestamp) / 1000.0
            }

            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                lines.append(SyncedLyricLine(timestamp: seconds, text: trimmed))
            }
        }

        guard !lines.isEmpty else { return nil }
        return lines.sorted { $0.timestamp < $1.timestamp }
    }

    private static func skipNullTerminatedString(in data: Data, from offset: Int, encoding: UInt8) -> Int {
        let isUTF16 = encoding == 1 || encoding == 2
        var i = offset
        if isUTF16 {
            while i + 1 < data.count {
                if data[i] == 0 && data[i + 1] == 0 { return i + 2 }
                i += 2
            }
        } else {
            while i < data.count {
                if data[i] == 0 { return i + 1 }
                i += 1
            }
        }
        return data.count
    }

    private static func readNullTerminatedString(in data: Data, from offset: Int, encoding: UInt8) -> (String, Int)? {
        let isUTF16 = encoding == 1 || encoding == 2
        var end = offset

        if isUTF16 {
            while end + 1 < data.count {
                if data[end] == 0 && data[end + 1] == 0 { break }
                end += 2
            }
            let strData = data[offset..<end]
            let swiftEncoding: String.Encoding = encoding == 2 ? .utf16BigEndian : .utf16
            let text = String(data: strData, encoding: swiftEncoding) ?? ""
            return (text, end + 2)
        } else {
            while end < data.count && data[end] != 0 {
                end += 1
            }
            let strData = data[offset..<end]
            let swiftEncoding: String.Encoding = encoding == 3 ? .utf8 : .isoLatin1
            let text = String(data: strData, encoding: swiftEncoding) ?? ""
            return (text, end + 1)
        }
    }

    // MARK: - Playlist Discovery

    static func scanPlaylists(in directory: URL) async -> [PlaylistFile] {
        let walk = Task.detached(priority: .userInitiated) { () -> [PlaylistFile] in
            let files = collectPlaylistFiles(in: directory)
            return files.compactMap { parsePlaylist(at: $0) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return await withTaskCancellationHandler {
            await walk.value
        } onCancel: {
            walk.cancel()
        }
    }

    /// Iterative walk; nested listing failures are skipped. Same
    /// `contentsOfDirectory` rationale as `collectAudioFiles`.
    private static func collectPlaylistFiles(in directory: URL) -> [URL] {
        let fm = FileManager.default
        guard let rootContents = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var results: [URL] = []
        var stack: [URL] = []
        consumeListing(rootContents, files: &results, stack: &stack, matching: playlistExtensions)
        while let current = stack.popLast() {
            if Task.isCancelled { break }
            guard let contents = try? fm.contentsOfDirectory(
                at: current,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            consumeListing(contents, files: &results, stack: &stack, matching: playlistExtensions)
        }
        return results
    }

    static func parsePlaylist(at url: URL) -> PlaylistFile? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            // Try Latin-1 as fallback
            guard let content = try? String(contentsOf: url, encoding: .isoLatin1) else {
                Log.scan.warning("Failed to read playlist: \(url.lastPathComponent)")
                return nil
            }
            return parsePlaylistContent(content, url: url)
        }
        return parsePlaylistContent(content, url: url)
    }

    private static func parsePlaylistContent(_ content: String, url: URL) -> PlaylistFile? {
        let ext = url.pathExtension.lowercased()
        let baseDir = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent

        let entries: [(rawPath: String, url: URL)]
        if ext == "pls" {
            entries = parsePLS(content, baseDir: baseDir)
        } else {
            entries = parseM3U(content, baseDir: baseDir)
        }

        return PlaylistFile(fileURL: url, name: name,
                            trackURLs: entries.map(\.url),
                            rawPaths: entries.map(\.rawPath))
    }

    private static func parseM3U(_ content: String, baseDir: URL) -> [(rawPath: String, url: URL)] {
        let lines = content.components(separatedBy: .newlines)
        var entries: [(rawPath: String, url: URL)] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            if let resolved = resolveTrackPath(trimmed, baseDir: baseDir) {
                entries.append((trimmed, resolved))
            }
        }
        return entries
    }

    private static func parsePLS(_ content: String, baseDir: URL) -> [(rawPath: String, url: URL)] {
        let lines = content.components(separatedBy: .newlines)
        var entries: [(rawPath: String, url: URL)] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Match File1=..., File2=..., etc.
            guard trimmed.lowercased().hasPrefix("file") else { continue }
            guard let eqIndex = trimmed.firstIndex(of: "=") else { continue }
            let path = String(trimmed[trimmed.index(after: eqIndex)...])
                .trimmingCharacters(in: .whitespaces)
            if let resolved = resolveTrackPath(path, baseDir: baseDir) {
                entries.append((path, resolved))
            }
        }
        return entries
    }

    static func resolveTrackPath(_ path: String, baseDir: URL) -> URL? {
        guard !path.isEmpty else { return nil }
        // Skip URLs (http://, https://)
        if path.lowercased().hasPrefix("http://") || path.lowercased().hasPrefix("https://") {
            return nil
        }
        let url: URL
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else {
            url = baseDir.appendingPathComponent(path).standardized
        }
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else { return nil }
        return url
    }
}
