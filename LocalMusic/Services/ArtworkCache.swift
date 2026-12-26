import CoreGraphics
import Foundation
import ImageIO
import SyncKit

/// Reads artwork from SyncKit and keeps what it decoded in memory. Nothing
/// goes to the disk, where SyncKit has it encrypted.
///
/// A `BlobReference` never points to anything else, so entries don't go stale.
///
/// `@unchecked Sendable` because `NSCache` is thread-safe but isn't marked so,
/// and everything else is immutable.
final class ArtworkCache: @unchecked Sendable {
    private let thumbnails = NSCache<NSString, CGImage>()
    private let fullImages = NSCache<NSString, CGImage>()
    private let colors = NSCache<NSString, CGColor>()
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
        colors.countLimit = 64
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
    func cached(_ reference: BlobReference, pixels: CGFloat, isFullSize: Bool = false) -> CGImage? {
        (isFullSize ? fullImages : thumbnails).object(forKey: key(reference, pixels))
    }

    /// Loads the image, scaled down so that its longer side has `pixels`.
    ///
    /// - Parameter isFullSize: for the large picture in Now Playing. Few of
    ///   those are kept.
    func image(_ reference: BlobReference, pixels: CGFloat, isFullSize: Bool = false) async -> CGImage? {
        let pixels = max(pixels, 1)
        if let image = cached(reference, pixels: pixels, isFullSize: isFullSize) { return image }
        guard !Task.isCancelled, let data = await data(reference), !Task.isCancelled else { return nil }
        guard let image = await decode(data, pixels: pixels) else { return nil }
        (isFullSize ? fullImages : thumbnails).setObject(image, forKey: key(reference, pixels))
        return image
    }

    /// The average color of the image, for the background of Now Playing.
    func averageColor(of reference: BlobReference) async -> CGColor? {
        let key = key(reference, 0)
        if let color = colors.object(forKey: key) { return color }
        guard let color = await image(reference, pixels: 80)?.averageColor else { return nil }
        colors.setObject(color, forKey: key)
        return color
    }

    private func decode(_ data: Data, pixels: CGFloat) async -> CGImage? {
        await withCheckedContinuation { continuation in
            decodeQueue.addOperation {
                continuation.resume(returning: CGImage.thumbnail(of: data, pixels: pixels))
            }
        }
    }
}

extension CGImage {
    /// Decodes a picture, scaled down so that its longer side has `pixels`.
    static func thumbnail(of data: Data, pixels: CGFloat) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        return CGImageSourceCreateWithData(data as CFData, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary)
        }
    }

    /// The mean of all pixels. Meant for small images: it reads every pixel.
    var averageColor: CGColor? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        func mean(_ channel: Int) -> CGFloat {
            let sum = stride(from: channel, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
            return CGFloat(sum) / CGFloat(width * height * 255)
        }
        return CGColor(srgbRed: mean(0), green: mean(1), blue: mean(2), alpha: 1)
    }
}
