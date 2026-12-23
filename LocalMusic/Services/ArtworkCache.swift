import ImageIO
import SyncKit
import UIKit

/// Reads artwork from SyncKit and keeps what it decoded in memory. Nothing
/// goes to the disk, where SyncKit has it encrypted.
///
/// A `BlobReference` never points to anything else, so entries don't go stale.
///
/// `@unchecked Sendable` because `NSCache` is thread-safe but isn't marked so,
/// and everything else is immutable.
final class ArtworkCache: @unchecked Sendable {
    private let thumbnails = NSCache<NSString, UIImage>()
    private let fullImages = NSCache<NSString, UIImage>()
    private let data: @Sendable (BlobReference) async -> Data?

    /// Decodes a few images at a time, so fast scrolling neither waits for
    /// each row nor starts them all.
    private let decodeQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.localmusic.artworkCache.decode"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// - Parameter data: reads an image file, or returns `nil` when it can't
    ///   be had now.
    init(data: @escaping @Sendable (BlobReference) async -> Data?) {
        self.data = data
        thumbnails.countLimit = 400
        fullImages.countLimit = 4
    }

    /// Artwork from `engine`, which fetches what isn't on this device.
    convenience init(engine: SyncEngine) {
        self.init { reference in
            do {
                if !engine.isOnDevice(reference) { try await engine.download(reference) }
                return try await engine.read(reference)
            } catch {
                if !(error is CancellationError) { Log.cache.debug("Artwork isn't available: \(error)") }
                return nil
            }
        }
    }

    /// The size is part of the key, so that rows, mosaic cells and the mini
    /// player don't share one bitmap.
    private func key(_ reference: BlobReference, _ pixels: CGFloat) -> NSString {
        "\(reference)|\(Int(pixels))" as NSString
    }

    /// The image if it's in memory. `pixels` is the longer side.
    func cached(_ reference: BlobReference, pixels: CGFloat, isFullSize: Bool = false) -> UIImage? {
        (isFullSize ? fullImages : thumbnails).object(forKey: key(reference, pixels))
    }

    /// Loads the image, scaled down so that its longer side has `pixels`.
    ///
    /// - Parameter isFullSize: for the large picture in Now Playing. Few of
    ///   those are kept.
    func image(_ reference: BlobReference, pixels: CGFloat, isFullSize: Bool = false) async -> UIImage? {
        let pixels = max(pixels, 1)
        if let image = cached(reference, pixels: pixels, isFullSize: isFullSize) { return image }
        guard !Task.isCancelled, let data = await data(reference), !Task.isCancelled else { return nil }
        guard let image = await decode(data, pixels: pixels) else { return nil }
        (isFullSize ? fullImages : thumbnails).setObject(image, forKey: key(reference, pixels))
        return image
    }

    private func decode(_ data: Data, pixels: CGFloat) async -> UIImage? {
        await withCheckedContinuation { continuation in
            decodeQueue.addOperation {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: pixels
                ]
                let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap {
                    CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary)
                }
                continuation.resume(returning: image.map { UIImage(cgImage: $0) })
            }
        }
    }
}
