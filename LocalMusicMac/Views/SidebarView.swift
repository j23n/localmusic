import SwiftUI
import SyncKit

struct SidebarView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var body: some View {
        @Bindable var app = app
        List(selection: $app.page) {
            Label("Library", systemImage: "music.note.list").tag(AppModel.Page.library)
            Label("Now Playing", systemImage: "play.circle").tag(AppModel.Page.nowPlaying)

            Section {
                ForEach(library.playlists) { playlist in
                    PlaylistRow(playlist: playlist).tag(AppModel.Page.playlist(playlist.id))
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
        .safeAreaInset(edge: .bottom, spacing: 0) { SyncStatusView() }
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
            Button("Delete Playlist…") { isConfirmingDelete = true }
        }
        .confirmationDialog("Delete “\(playlist.name)”?", isPresented: $isConfirmingDelete) {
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

/// The artwork of the first four songs that differ.
struct PlaylistMosaic: View {
    let playlist: Playlist
    let size: CGFloat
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
        .clipShape(.rect(cornerRadius: size > 60 ? 10 : 5))
        .accessibilityHidden(true)
    }

    private func picture(_ artwork: BlobReference?, _ size: CGFloat) -> some View {
        ArtworkView(artwork: artwork, pointSize: size)
            .frame(width: size, height: size)
            .clipped()
    }
}

private struct SyncStatusView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @Environment(\.openSettings) private var openSettings

    private var status: SidebarStatus {
        SidebarStatus(.init(
            importProgress: library.importProgress, isImporting: library.isImporting, exportProgress: app.exportProgress,
            phase: sync.phase, isSyncing: sync.isSyncing, devices: sync.devices.count, warnings: sync.warnings.count,
            problem: sync.problem, uploadsLeft: sync.uploadsLeft, downloadsLeft: sync.downloadsLeft
        ))
    }

    private var symbol: String {
        switch status.kind {
        case .off: "icloud.slash"
        case .busy: "icloud"
        case .done: "checkmark.icloud"
        case .trouble: "exclamationmark.icloud"
        }
    }

    var body: some View {
        let status = status
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Button {
                    app.settingsTab = .sync
                    openSettings()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: symbol)
                            .font(.title3)
                            .foregroundStyle(status.kind == .trouble ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(status.title).fontWeight(.medium)
                            Text(status.detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the sync settings")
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
        } else if sync.phase == .on || sync.phase == .catchingUp {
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
