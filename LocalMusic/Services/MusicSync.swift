import Foundation
import SyncKit
import SyncKitUI

/// What SyncKit's shared screens need from the library.
struct MusicSync: SyncService {
    let vault: MusicVault
    let library: LibraryStore
    let place: SyncPlace
    /// Whether every song is kept on this device, or only what's played.
    let keepsAllSongs: @MainActor @Sendable () -> Bool

    var engine: SyncEngine { vault.engine }
    var cloud: CloudKitObjectStore? { place.cloud }
    var hasStore: Bool { place.hasStore }

    // MARK: - The library

    func contents() async -> SyncContents? {
        let (tracks, playlists) = await (library.tracks, library.playlists)
        var parts: [String] = []
        if !tracks.isEmpty { parts.append(await WindowText.count(tracks.count, "song")) }
        if !playlists.isEmpty { parts.append(await WindowText.count(playlists.count, "playlist")) }
        guard !parts.isEmpty else { return nil }
        // Songs of one album share their artwork.
        let files = Set(tracks.map(\.audio) + tracks.compactMap(\.artwork))
        return SyncContents(parts.joined(separator: " and "), bytes: files.reduce(0) { $0 + Int64($1.size) })
    }

    func title(of id: EntityID) async -> String? { await library.name(of: id) }
    func apply(_ report: SyncReport) async throws { try await library.apply(report.changed) }
    func reload() async throws { try await library.reload() }

    func delete(_ id: EntityID) async throws {
        // Songs leave the playlists too.
        if id.kind == Track.kind { try await vault.deleteSongs([id]) } else { try await engine.delete(id) }
        try await library.reload()
    }

    /// Does what SyncKit's own does, and logs what went wrong.
    func sync() async throws -> SyncReport {
        do {
            let report = try await engine.sync()
            try await handle(report)
            return report
        } catch {
            if !(error is CancellationError) { Log.sync.error("Sync failed: \(error)") }
            // Some of it may have been done.
            if let partial = try? await engine.unhandledChanges() { try? await handle(partial) }
            throw error
        }
    }

    // MARK: - Songs and artwork

    func transfer() async throws {
        var failure: (any Error)?
        do { try await engine.uploadBlobs() } catch {
            Log.sync.error("Upload failed: \(error)")
            failure = error
        }
        do { try await download() } catch { failure = failure ?? error }
        await library.refreshBlobs()
        if let failure { throw failure }
    }

    private func download() async throws {
        var wanted = try await engine.blobsElsewhere()
        // Artwork is small, and lists show it all the time.
        if await !keepsAllSongs() {
            let artwork = await Set(library.tracks.compactMap(\.artwork))
            wanted.removeAll { !artwork.contains($0) }
        }
        for (index, blob) in wanted.enumerated() {
            try Task.checkCancellation()
            do { try await engine.download(blob) } catch let error as ObjectStoreError {
                Log.sync.warning("Downloads stopped: \(error)")
                throw error
            } catch {
                // The device that has it may still be uploading it.
                Log.sync.debug("Not downloaded: \(error)")
            }
            if index % 20 == 19 { await library.refreshBlobs() }
        }
    }

    func transfers() async -> SyncTransfers {
        var transfers = SyncTransfers(uploadsLeft: (try? await engine.blobsToUpload().count) ?? 0)
        if await keepsAllSongs(), let elsewhere = try? await Set(engine.blobsElsewhere()) {
            let songs = await library.tracks, here = songs.count { !elsewhere.contains($0.audio) }
            if here < songs.count { transfers.download = SyncProgress(done: here, total: songs.count, unit: "songs") }
        }
        return transfers
    }
}

extension SyncAppInfo {
    static let localMusic = SyncAppInfo(name: "LocalMusic", tagline: "Your own music, on your own devices", content: "music", isPlural: false)
}

extension SyncText {
    @MainActor static var localMusic: SyncText { SyncText(app: .localMusic) }
}
