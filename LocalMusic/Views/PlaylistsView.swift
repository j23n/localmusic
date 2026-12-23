import SwiftUI
import SyncKit

/// The playlists in a narrow window.
struct PlaylistsView: View {
    // Doesn't observe `AudioPlayerManager` for the same reason as `LibraryView`:
    // playback ticks shouldn't re-render the playlist list.
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    private var path: Binding<[EntityID]> {
        Binding(
            get: { app.openPlaylist.map { [$0] } ?? [] },
            set: { app.page = $0.last.map { AppModel.Page.playlist($0) } ?? .playlists }
        )
    }

    var body: some View {
        NavigationStack(path: path) {
            Group {
                if library.playlists.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(library.playlists) { playlist in
                            NavigationLink(value: playlist.id) { playlistRow(playlist) }
                                .listRowSeparator(.hidden)
                                .listRowInsets(.vertical, 0)
                                .contextMenu {
                                    Button("Delete Playlist", systemImage: "trash", role: .destructive) { delete(playlist) }
                                }
                        }
                        .onDelete { library.deletePlaylists(at: $0) }
                    }
                    .denseList()
                }
            }
            .navigationTitle("Playlists")
            .navigationDestination(for: EntityID.self) { PlaylistDetailView(id: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Playlist", systemImage: "plus") { app.newPlaylistSongs = [] }
                }
            }
        }
    }

    private func delete(_ playlist: Playlist) {
        if let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
            library.deletePlaylists(at: IndexSet(integer: index))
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
            PlaylistMosaic(playlist: playlist, size: 52, cornerRadius: 10)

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
