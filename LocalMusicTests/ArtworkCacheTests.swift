import CoreGraphics
import Foundation
import ImageIO
import SyncKit
import Testing
import UniformTypeIdentifiers
@testable import LocalMusic

@MainActor
struct ArtworkCacheTests {

    @Test func image_isScaledDown() async throws {
        let cache = ArtworkCache { [png = try picture(width: 400, height: 200)] _ in png }
        let image = try #require(await cache.image(reference(1), pixels: 100))
        #expect(image.width == 100)
        #expect(image.height == 50)
    }

    @Test func image_secondCallReadsNothing() async throws {
        let reads = Protected(0)
        let cache = ArtworkCache { [png = try picture()] _ in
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
        let cache = ArtworkCache { [png = try picture()] _ in png }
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
        let png = try picture()
        data.withLock { $0 = png }
        #expect(await cache.image(try reference(1), pixels: 50) != nil)
    }

    @Test func image_comesFromTheLibrary() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let track = try await folder.addSong("One", artwork: try picture(), to: vault)
        #expect(await ArtworkCache(engine: vault.engine).image(try #require(track.artwork), pixels: 50) != nil)
    }

    @Test func averageColor_isTheMeanOfAllPixels() async throws {
        let cache = ArtworkCache { [png = try Fixtures.picture(left: 1, right: 0)] _ in png }
        let color = try #require(await cache.averageColor(of: try reference(1)))
        let red = try #require(color.components?.first)
        #expect(abs(red - 0.5) < 0.05)
    }

    // MARK: - Helpers

    private func reference(_ number: Int) throws -> BlobReference {
        let id = "00000000-0000-4000-8000-00000000000\(number)"
        return try #require(BlobReference("\(id)/\(id)/1/\(String(repeating: "0", count: 64))"))
    }

    private func picture(width: Int = 100, height: Int = 100) throws -> Data { try Fixtures.picture(width: width, height: height) }
}
