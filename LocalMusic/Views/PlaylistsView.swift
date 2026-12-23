import SwiftUI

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
                            .listRowInsets(.vertical, 0)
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
