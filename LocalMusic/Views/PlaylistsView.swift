import SwiftUI
import SyncKit

struct PlaylistsView: View {
    // Doesn't observe `AudioPlayerManager` for the same reason as `LibraryView`:
    // playback ticks shouldn't re-render the playlist list.
    @Environment(LibraryStore.self) private var library
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""

    var body: some View {
        NavigationStack {
            Group {
                if library.playlists.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(library.playlists) { playlist in
                            NavigationLink {
                                PlaylistDetailView(id: playlist.id)
                            } label: {
                                playlistRow(playlist)
                            }
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        }
                        .onDelete { offsets in
                            library.deletePlaylists(at: offsets)
                        }
                    }
                    .listStyle(.plain)
                    .listSectionSpacing(.compact)
                    .environment(\.defaultMinListRowHeight, 0)
                }
            }
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    } label: {
                        Label("New Playlist", systemImage: "plus")
                    }
                    .disabled(library.status != .ready)
                }
            }
            .alert("New Playlist", isPresented: $showNewPlaylistAlert) {
                TextField("Playlist name", text: $newPlaylistName)
                Button("Cancel", role: .cancel) { }
                Button("Create") {
                    library.createPlaylist(name: newPlaylistName)
                }
            } message: {
                Text("Enter a name for the new playlist.")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 100, height: 100)
                Image(systemName: "rectangle.stack")
                    .font(.system(size: 40))
                    .foregroundColor(Color.accentColor)
            }
            Text("No Playlists")
                .font(.title3)
                .fontWeight(.medium)
            Text("Tap + to create one. Importing a folder also brings its .m3u and .pls files.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func playlistRow(_ playlist: Playlist) -> some View {
        HStack(spacing: 14) {
            PlaylistMosaicView(entries: playlist.entries)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name)
                    .font(.callout)
                    .fontWeight(.medium)
                Text("\(playlist.entries.count) track\(playlist.entries.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Playlist Mosaic Thumbnail

struct PlaylistMosaicView: View {
    let entries: [Playlist.Entry]
    @Environment(LibraryStore.self) private var library

    /// Artwork of the first four songs that have some.
    private var artwork: [BlobReference] {
        var result: [BlobReference] = []
        for entry in entries {
            if result.count >= 4 { break }
            if let artwork = library.track(entry.track)?.artwork { result.append(artwork) }
        }
        return result
    }

    var body: some View {
        GeometryReader { geo in
            let half = geo.size.width / 2
            let artwork = artwork
            if artwork.isEmpty {
                ZStack {
                    Color(white: 0.85).opacity(0.5)
                    Image(systemName: "music.note.list")
                        .font(.body)
                        .foregroundStyle(Color(white: 0.55))
                }
            } else if artwork.count == 1 {
                ArtworkView(artwork: artwork[0], pointSize: geo.size.width)
            } else {
                let grid = padded(artwork, to: 4)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        cell(grid[0], side: half)
                        cell(grid[1], side: half)
                    }
                    HStack(spacing: 0) {
                        cell(grid[2], side: half)
                        cell(grid[3], side: half)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ artwork: BlobReference?, side: CGFloat) -> some View {
        if let artwork {
            ArtworkView(artwork: artwork, pointSize: side)
                .frame(width: side, height: side)
                .clipped()
        } else {
            Color(white: 0.85).opacity(0.5)
                .frame(width: side, height: side)
        }
    }

    private func padded(_ artwork: [BlobReference], to count: Int) -> [BlobReference?] {
        var result: [BlobReference?] = artwork
        while result.count < count { result.append(nil) }
        return result
    }
}
