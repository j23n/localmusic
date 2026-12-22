import AVFoundation
import SyncKit
import UniformTypeIdentifiers

/// Gives AVFoundation a song's audio from SyncKit's encrypted copy, part by
/// part, so it never lies on the disk as a readable file.
///
/// `@unchecked Sendable` because its only mutable state is behind a lock.
final class SongAssetLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    /// Not a scheme that AVFoundation knows, so it asks the loader.
    private static let scheme = "localmusic-song"
    /// How much to decrypt at a time.
    private static let partSize = 1 << 20

    private let engine: SyncEngine
    private let audio: BlobReference
    private let fileExtension: String
    private let queue = DispatchQueue(label: "com.localmusic.songAssetLoader", qos: .userInitiated)
    private let tasks = Protected<[ObjectIdentifier: Task<Void, Never>]>([:])

    init(engine: SyncEngine, track: Track) {
        self.engine = engine
        audio = track.audio
        fileExtension = track.fileExtension
    }

    deinit { tasks.withLock { $0.values.forEach { $0.cancel() } } }

    /// The song as an asset. It holds its loader only weakly, so the caller
    /// keeps the loader for as long as it uses the asset.
    func asset() -> AVURLAsset? {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = "song"
        components.path = "/audio." + fileExtension
        guard let url = components.url else { return nil }
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    /// A request may be answered from any thread, but isn't marked `Sendable`.
    private struct Request: @unchecked Sendable {
        let loading: AVAssetResourceLoadingRequest
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        if let information = loadingRequest.contentInformationRequest {
            information.contentType = (UTType(filenameExtension: fileExtension) ?? .audio).identifier
            information.contentLength = Int64(audio.size)
            information.isByteRangeAccessSupported = true
        }
        let request = Request(loading: loadingRequest), id = ObjectIdentifier(loadingRequest)
        tasks.withLock { tasks in
            tasks[id] = Task { [weak self, engine, audio] in
                await Self.answer(request, with: audio, from: engine)
                _ = self?.tasks.withLock { $0.removeValue(forKey: id) }
            }
        }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        tasks.withLock { $0.removeValue(forKey: ObjectIdentifier(loadingRequest)) }?.cancel()
    }

    private static func answer(_ request: Request, with audio: BlobReference, from engine: SyncEngine) async {
        do {
            if let data = request.loading.dataRequest {
                var offset = Int(data.requestedOffset)
                let end = data.requestsAllDataToEndOfResource ? audio.size : min(audio.size, offset + data.requestedLength)
                while offset < end {
                    try Task.checkCancellation()
                    let part = try await engine.read(audio, in: offset..<min(offset + partSize, end))
                    try Task.checkCancellation()
                    data.respond(with: part)
                    offset += part.count
                }
            }
            request.loading.finishLoading()
        } catch is CancellationError {
            // AVFoundation cancelled it and expects no answer.
        } catch {
            Log.player.error("Couldn't read audio: \(error)")
            request.loading.finishLoading(with: error)
        }
    }
}
