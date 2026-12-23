import SwiftUI
import SyncKit

/// The artwork of the first four songs that differ, or of one song when
/// there are fewer than four.
struct PlaylistMosaic: View {
    let playlist: Playlist
    let size: CGFloat
    var cornerRadius: CGFloat = 5
    @Environment(LibraryStore.self) private var library

    private var pictures: [BlobReference] {
        var result: [BlobReference] = []
        for entry in playlist.entries {
            guard result.count < 4 else { break }
            if let artwork = library.track(entry.track)?.artwork, !result.contains(artwork) { result.append(artwork) }
        }
        return result
    }

    var body: some View {
        // `track(_:)` isn't observed, but the list of tracks is.
        let _ = library.tracks.count
        let pictures = pictures
        Group {
            if pictures.count == 4 {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow { picture(pictures[0], size / 2); picture(pictures[1], size / 2) }
                    GridRow { picture(pictures[2], size / 2); picture(pictures[3], size / 2) }
                }
            } else {
                picture(pictures.first, size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }

    private func picture(_ artwork: BlobReference?, _ size: CGFloat) -> some View {
        ArtworkView(artwork: artwork, pointSize: size, placeholderIcon: "music.note.list")
            .frame(width: size, height: size)
            .clipped()
    }
}
