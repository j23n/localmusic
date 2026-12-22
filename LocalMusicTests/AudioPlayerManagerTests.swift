import CoreGraphics
import MediaPlayer
import Testing
@testable import LocalMusic

/// Regression tests for `AudioPlayerManager` integration with MediaPlayer.
struct AudioPlayerManagerTests {

    // MPMediaItemArtwork calls its request handler on a background queue.
    // When the handler is defined inside a @MainActor method, Swift 6 silently
    // inherits MainActor isolation, causing a runtime crash
    // (_dispatch_assert_queue_fail) when MediaPlayer invokes it off-main.
    // The fix is to mark the closure @Sendable.
    @Test func artworkRequestHandlerCanBeCalledOffMainActor() async throws {
        let png = try Fixtures.picture()
        let cache = ArtworkCache { _ in png }
        let reference = Fixtures.track(title: "A").audio
        let image = try #require(await cache.image(reference, pixels: 100))
        let artwork = AudioPlayerManager.mediaItemArtwork(image)

        let isThere = await Task.detached {
            artwork.image(at: CGSize(width: 50, height: 50)) != nil
        }.value

        #expect(isThere)
    }
}
