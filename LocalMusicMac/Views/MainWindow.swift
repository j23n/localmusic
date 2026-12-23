import SwiftUI
import SyncKit

struct MainWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @State private var summary: String?

    private var isEmpty: Bool { library.tracks.isEmpty && library.playlists.isEmpty }

    var body: some View {
        @Bindable var app = app
        content
            .fileImporter(isPresented: $app.isPickingImport, allowedContentTypes: [.folder]) { result in
                if case .success(let folder) = result { library.importSongs(from: folder) }
            }
            .fileDialogMessage("LocalMusic keeps its own encrypted copy of the songs in the folder. The originals stay, so the songs take up space twice.")
            .fileDialogConfirmationLabel("Import")
            .onChange(of: library.importSummary) { _, new in
                if let new { summary = ImportText.summary(new) }
            }
            .alert("Import Finished", isPresented: $summary.isSet()) {} message: { Text(summary ?? "") }
            .alert("Something Went Wrong", isPresented: Binding(
                get: { library.errorMessage != nil },
                set: { if !$0 { library.errorMessage = nil } }
            )) {} message: { Text(library.errorMessage ?? "") }
            .onChange(of: library.tracks) { _, _ in
                app.player.refreshTrackMetadata { library.track($0) }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch library.status {
        case .opening:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message, let isUnreadable):
            LibraryFailedView(message: message, isUnreadable: isUnreadable)
        case .ready where isEmpty:
            WelcomeView()
        case .ready:
            LibraryWindow()
        }
    }
}

extension Binding {
    /// Whether there is a value. Setting it to `false` removes the value.
    func isSet<Wrapped: Sendable>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(get: { wrappedValue != nil }, set: { if !$0 { wrappedValue = nil } })
    }
}

/// The sidebar, the page it picks, and the player under both.
struct LibraryWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync

    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            NavigationSplitView {
                SidebarView()
                    .navigationSplitViewColumnWidth(min: 190, ideal: 224, max: 320)
            } detail: {
                switch app.page ?? .library {
                case .library: LibraryPage()
                case .nowPlaying: NowPlayingPage()
                case .playlist(let id): PlaylistPage(id: id).id(id)
                }
            }
            Divider()
            PlayerBar()
        }
        .sheet(isPresented: $app.newPlaylistSongs.isSet()) { NewPlaylistSheet() }
        .confirmationDialog(
            MacText.deleteTitle(app.songsToDelete),
            isPresented: Binding(get: { !app.songsToDelete.isEmpty }, set: { if !$0 { app.songsToDelete = [] } })
        ) {
            Button("Delete", role: .destructive) { app.deleteSongs() }
        } message: {
            Text(MacText.deleteMessage(app.songsToDelete, phase: sync.phase, devices: sync.devices.count))
        }
        .onChange(of: library.playlists) { _, _ in
            // Deleted, here or on another device.
            if case .playlist(let id) = app.page, library.playlist(id) == nil { app.page = .library }
        }
    }
}

struct NewPlaylistSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    private var canCreate: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Form {
            TextField("Name", text: $name, prompt: Text("Playlist name"))
                .onSubmit(create)
        }
        .formStyle(.grouped)
        .navigationTitle("New Playlist")
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Create", action: create).disabled(!canCreate) }
        }
    }

    private func create() {
        guard canCreate else { return }
        let songs = app.newPlaylistSongs ?? []
        if let playlist = library.createPlaylist(name: name) {
            library.add(songs, to: playlist.id)
            app.page = .playlist(playlist.id)
        }
        dismiss()
    }
}

struct LibraryFailedView: View {
    let message: String
    let isUnreadable: Bool
    @Environment(AppModel.self) private var app
    @State private var isConfirming = false

    var body: some View {
        ContentUnavailableView {
            Label("Library Can't Be Opened", systemImage: "lock.trianglebadge.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { Task { await app.open() } }
                .buttonStyle(.borderedProminent)
            if isUnreadable {
                Button("Start Over…") { isConfirming = true }
            }
        }
        .confirmationDialog("Delete this Mac's copy?", isPresented: $isConfirming) {
            Button("Delete and Start Over", role: .destructive) { Task { await app.open(startingOver: true) } }
        } message: {
            Text("Songs and changes that hadn't synced are lost. Then import your folder again, or add this Mac to your synced library.")
        }
    }
}
