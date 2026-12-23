import SwiftUI
import SyncKit

/// Shows a song's artwork, or a placeholder until it's there.
struct ArtworkView: View {
    let artwork: BlobReference?
    let pointSize: CGFloat
    var fullResolution: Bool = false
    var placeholderIcon: String = "music.note"
    /// Off when something else is drawn on the artwork.
    var showsPlaceholderIcon = true

    @Environment(LibraryStore.self) private var library
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?

    private struct Request: Equatable {
        let artwork: BlobReference?
        let pixels: CGFloat
        /// Artwork that was missing is tried again after a sync.
        let revision: Int
    }

    private var request: Request {
        Request(artwork: artwork, pixels: max(pointSize * displayScale, 1), revision: image == nil ? library.revision : 0)
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color(white: 0.85).opacity(0.5)
                    Image(systemName: placeholderIcon)
                        .font(.body)
                        .foregroundStyle(Color(white: 0.55))
                        .opacity(showsPlaceholderIcon ? 1 : 0)
                }
            }
        }
        .task(id: request) {
            await load(request)
        }
    }

    private func load(_ request: Request) async {
        guard let artwork = request.artwork, let cache = library.artwork else {
            image = nil
            return
        }
        if let cached = cache.cached(artwork, pixels: request.pixels, isFullSize: fullResolution) {
            image = cached
            return
        }
        let loaded = await cache.image(artwork, pixels: request.pixels, isFullSize: fullResolution)
        if !Task.isCancelled { image = loaded }
    }
}
