import SwiftUI
import SyncKit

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
        .safeAreaInset(edge: .bottom, spacing: 0) { SyncStatusView() }
        #else
        .safeAreaBar(edge: .bottom, spacing: 0) { SyncStatusView() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { SettingsButton { app.sheet = .settings } }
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

private struct SyncStatusView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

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
                    #if os(macOS)
                    app.settingsTab = .sync
                    openSettings()
                    #else
                    app.sheet = .sync
                    #endif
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
