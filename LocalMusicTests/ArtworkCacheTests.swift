import SyncKit
import Testing
import UIKit
@testable import LocalMusic

@MainActor
struct ArtworkCacheTests {

    @Test func image_isScaledDown() async throws {
        let cache = ArtworkCache { [png = picture(width: 400, height: 200)] _ in png }
        let image = try #require(await cache.image(reference(1), pixels: 100))
        #expect(image.size == CGSize(width: 100, height: 50))
    }

    @Test func image_secondCallReadsNothing() async throws {
        let reads = Protected(0)
        let cache = ArtworkCache { [png = picture()] _ in
            reads.withLock { $0 += 1 }
            return png
        }
        let first = await cache.image(try reference(1), pixels: 50), second = await cache.image(try reference(1), pixels: 50)
        #expect(first != nil)
        #expect(first === second)
        #expect(first === cache.cached(try reference(1), pixels: 50))
        #expect(reads.withLock { $0 } == 1)
    }

    @Test func cached_isPerSizeAndPicture() async throws {
        let cache = ArtworkCache { [png = picture()] _ in png }
        _ = await cache.image(try reference(1), pixels: 50)
        #expect(cache.cached(try reference(1), pixels: 80) == nil)
        #expect(cache.cached(try reference(1), pixels: 50, isFullSize: true) == nil)
        #expect(cache.cached(try reference(2), pixels: 50) == nil)
    }

    @Test func image_missingOrBrokenIsNilAndTriedAgain() async throws {
        let data = Protected<Data?>(nil)
        let cache = ArtworkCache { _ in data.withLock { $0 } }
        #expect(await cache.image(try reference(1), pixels: 50) == nil)
        data.withLock { $0 = Data("not a picture".utf8) }
        #expect(await cache.image(try reference(1), pixels: 50) == nil)
        let png = picture()
        data.withLock { $0 = png }
        #expect(await cache.image(try reference(1), pixels: 50) != nil)
    }

    @Test func image_comesFromTheLibrary() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let track = try await folder.addSong("One", artwork: picture(), to: vault)
        #expect(await ArtworkCache(engine: vault.engine).image(try #require(track.artwork), pixels: 50) != nil)
    }

    // MARK: - Helpers

    private func reference(_ number: Int) throws -> BlobReference {
        let id = "00000000-0000-4000-8000-00000000000\(number)"
        return try #require(BlobReference("\(id)/\(id)/1/\(String(repeating: "0", count: 64))"))
    }

    private func picture(width: CGFloat = 100, height: CGFloat = 100) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }
}
