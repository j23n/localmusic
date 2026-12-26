import SwiftUI
import SyncKit
import SyncKitUI

struct SidebarView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var body: some View {
        @Bindable var app = app
        List(selection: $app.page) {
            Label("Library", systemImage: "music.note.list").tag(AppModel.Page.library).sidebarRow()
            Label("Now Playing", systemImage: "play.circle").tag(AppModel.Page.nowPlaying).sidebarRow()

            Section {
                ForEach(library.playlists) { playlist in
                    PlaylistRow(playlist: playlist).stores(of: app).tag(AppModel.Page.playlist(playlist.id)).sidebarRow()
                }
            } header: {
                HStack {
                    Text("Playlists")
                    Spacer()
                    Button("New Playlist", systemImage: "plus") { app.newPlaylistSongs = [] }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("New Playlist")
                }
            }
        }
        #if os(macOS)
        .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
        #else
        .safeAreaBar(edge: .bottom, spacing: 0) { SidebarFooter() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
        }
        #endif
    }
}

private extension View {
    /// Keeps the rows as low as a finger allows, which is lower than the
    /// system's.
    func sidebarRow() -> some View {
        #if os(macOS)
        self
        #else
        listRowInsets(.vertical, 6)
        #endif
    }
}

private struct PlaylistRow: View {
    let playlist: Playlist
    @Environment(LibraryStore.self) private var library
    @State private var isTargeted = false
    @State private var isConfirmingDelete = false

    var body: some View {
        HStack(spacing: 9) {
            PlaylistMosaic(playlist: playlist, size: 28)
            Text(playlist.name).lineLimit(1)
        }
        .badge(playlist.entries.count)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .overlay {
            if isTargeted { RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 2) }
        }
        .dropDestination(for: DraggedSong.self) { songs, _ in
            library.add(songs.compactMap(\.track), to: playlist.id)
            return true
        } isTargeted: { isTargeted = $0 }
        .contextMenu {
            Button("Delete Playlist…", role: .destructive) { isConfirmingDelete = true }
        }
        .confirmationDialog("Delete “\(playlist.name)”?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Playlist", role: .destructive) {
                if let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
                    library.deletePlaylists(at: IndexSet(integer: index))
                }
            }
        } message: {
            Text("Its songs stay in your library.")
        }
    }
}

/// How an import or export is going, and otherwise how sync is.
private struct SidebarFooter: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync

    private var transfer: TransferStatus? {
        TransferStatus(importProgress: library.importProgress, isImporting: library.isImporting, exportProgress: app.exportProgress)
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                if let transfer {
                    TransferRow(status: transfer)
                } else if let model = sync.model {
                    SettingsOpener(part: .sync) { SyncStatusRow(model: model) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the sync settings")
                }
                action
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
    }

    @ViewBuilder
    private var action: some View {
        if library.isImporting {
            Button("Stop Importing", systemImage: "xmark.circle.fill") { library.cancelImport() }
                .modifier(SidebarButton())
        } else if app.exportProgress != nil {
            Button("Stop Exporting", systemImage: "xmark.circle.fill") { app.cancelExport() }
                .modifier(SidebarButton())
        } else if sync.isOn {
            Button("Sync Now", systemImage: "arrow.clockwise") { Task { await sync.sync() } }
                .modifier(SidebarButton())
                .disabled(sync.isSyncing)
        }
    }

    private struct SidebarButton: ViewModifier {
        func body(content: Content) -> some View {
            content.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}

/// Looks like SyncKit's row in the same place.
private struct TransferRow: View {
    let status: TransferStatus

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: status.symbol).font(.title3).foregroundStyle(.secondary).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(status.title).fontWeight(.medium)
                Text(status.detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
