#if os(macOS)
import AVFoundation
import CryptoKit
import Foundation

/// A song that was bought in the iTunes Store, as the file that the Music app
/// downloaded.
struct Purchase: Sendable, Equatable {
    let file: URL
    /// Names what was bought. It stays the same when the Music app writes other
    /// tags into the file. It's a hash, so it doesn't say what was bought.
    let key: String

    /// `nil` for every other file. The store writes the buyer's account and
    /// the date into each song. Ripped CDs have neither, and songs from an
    /// Apple Music subscription are protected.
    init?(at file: URL) async {
        guard file.pathExtension.lowercased() == "m4a" else { return nil }
        let asset = AVURLAsset(url: file)
        guard let isProtected = try? await asset.load(.hasProtectedContent), !isProtected,
              let items = try? await asset.loadMetadata(for: .iTunesMetadata) else { return nil }
        var account: String?, date: String?, song: String?
        for item in items {
            switch item.identifier {
            case .iTunesMetadataAppleID?: account = try? await item.load(.stringValue)
            case Self.purchaseDate?: date = try? await item.load(.stringValue)
            case .iTunesMetadataSongID?: song = try? await item.load(.stringValue)
            default: break
            }
        }
        guard let buyer = [account, date].compactMap({ $0 }).first(where: { !$0.isEmpty }) else { return nil }
        // Without the song's number in the store, the file's content names it.
        guard let name = try? song ?? MusicVault.trackID(forFileAt: file).name else { return nil }
        self.file = file
        key = SHA256.hash(data: Data("\(buyer)/\(name)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// AVFoundation has no name for it.
    private static let purchaseDate = AVMetadataIdentifier("itsk/purd")

    /// Whether the Music app is still downloading `file`. It keeps unfinished
    /// files in a folder of their own, until it moves them to the others.
    static func isDownloading(_ file: URL, in folder: URL) -> Bool {
        let folders = FolderImporter.path(of: file, in: folder).split(separator: "/").dropLast()
        return folders.contains { $0 == "Downloads" || $0.hasSuffix(".tmp") }
    }
}
#endif
