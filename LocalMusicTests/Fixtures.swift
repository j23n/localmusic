import CoreGraphics
import Foundation
import ImageIO
import SyncKit
import UniformTypeIdentifiers
@testable import LocalMusic

/// Shared helpers for building lightweight `Track` values without a vault.
/// Their audio doesn't exist.
enum Fixtures {

    static func track(
        title: String,
        artist: String = "Artist",
        album: String = "Album",
        duration: Double = 180
    ) -> Track {
        let name = UUID().uuidString.lowercased()
        let hash = String(repeating: "0", count: 64)
        return Track(
            id: EntityID(kind: Track.kind, name: name)!,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            fileExtension: "mp3",
            audio: BlobReference("\(name)/\(name)/1/\(hash)")!,
            artwork: nil,
            hasLyrics: false
        )
    }

    /// Generates `count` tracks with deterministic titles "T0", "T1", ….
    static func tracks(_ count: Int) -> [Track] {
        (0..<count).map { track(title: "T\($0)") }
    }

    /// A PNG whose left and right halves have these shades of red.
    static func picture(width: Int = 100, height: Int = 100, left: CGFloat = 1, right: CGFloat = 1) throws -> Data {
        try picture(width: width, height: height) { context in
            context.setFillColor(red: left, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            context.setFillColor(red: right, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
    }

    static func picture(width: Int, height: Int, _ draw: (CGContext) -> Void) throws -> Data {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw CocoaError(.featureUnsupported) }
        draw(context)
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.featureUnsupported)
        }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.featureUnsupported) }
        return data as Data
    }
}
