import SwiftUI

/// A window of the app. Its width alone decides what it shows: a sidebar,
/// tables and a player bar, or tabs. That's the same on every device, so a
/// small window on a Mac has tabs, too.
struct AppWindow: View {
    @State private var app: AppModel
    /// Tries to open the library again, or with `true` deletes this device's
    /// copy first.
    private let onRetry: (_ startingOver: Bool) async -> Void
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    /// `nil` until the window has its size.
    @State private var width: CGFloat?
    @State private var importSummary: String?

    /// What the sidebar and a table with its four columns need.
    static let wideWidth: CGFloat = 780

    init(app: AppModel, onRetry: @escaping (_ startingOver: Bool) async -> Void) {
        _app = State(initialValue: app)
        self.onRetry = onRetry
    }

    private var isEmpty: Bool { library.tracks.isEmpty && library.playlists.isEmpty }

    /// An iPhone on its side is wide, but not high enough.
    private var isWide: Bool {
        (width ?? 0) >= Self.wideWidth && widthClass != .compact && heightClass != .compact
    }

    var body: some View {
        let songsToDelete = app.songsToDelete
        content
            // Also lets a Mac's window become smaller than the sidebar and the
            // tables, which then make room for the tabs.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .modifier(NewPlaylistPrompt())
            // On an iPad, a confirmation dialog would point at the whole window.
            .alert(
                WindowText.deleteTitle(songsToDelete),
                isPresented: Binding(get: { !songsToDelete.isEmpty }, set: { if !$0 { app.songsToDelete = [] } })
            ) {
                Button("Delete", role: .destructive) { library.deleteSongs(Set(songsToDelete.map(\.id))) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(WindowText.deleteMessage(songsToDelete, phase: sync.phase, devices: sync.devices.count))
            }
            .modifier(TransferAlerts(importSummary: $importSummary))
            .errorAlert(Binding(get: { library.errorMessage }, set: { library.errorMessage = $0 }))
            #if os(iOS)
            .sheet(item: $app.settingsSheet) { SettingsView(part: $0).environment(app) }
            #endif
            .sheet(isPresented: $app.isRecognizing) { RecognizeView().environment(app) }
            .importPicker(isPresented: $app.isPickingImport)
            .exportPicker($app.pendingExport)
            .onChange(of: library.importSummary) { _, new in
                // The settings say it themselves.
                if let new, app.settingsSheet == nil { importSummary = ImportText.summary(new) }
            }
            .onChange(of: library.playlists) { _, _ in
                app.leaveDeletedPlaylist(for: isWide ? .library : .playlists)
            }
            .environment(app)
    }

    @ViewBuilder
    private var content: some View {
        switch library.status {
        case .opening:
            ProgressView()
        case .failed(let message, let isUnreadable):
            LibraryFailedView(message: message, isUnreadable: isUnreadable, onRetry: onRetry)
        case .ready where isEmpty:
            WelcomeView()
        case .ready:
            if width != nil {
                if isWide { LibraryWindow() } else { MainTabs() }
            }
        }
    }
}

/// Says what an import or an export did.
private struct TransferAlerts: ViewModifier {
    @Binding var importSummary: String?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        @Bindable var app = app
        content
            .alert("Import Finished", isPresented: $importSummary.isSet()) {
                Button("OK") {}
            } message: {
                Text(importSummary ?? "")
            }
            .alert("Export Finished", isPresented: $app.exportSummary.isSet()) {
                Button("OK") {}
            } message: {
                Text(app.exportSummary ?? "")
            }
    }
}

/// Asks for the name of a new playlist.
private struct NewPlaylistPrompt: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New Playlist", isPresented: Binding(
            get: { app.newPlaylistSongs != nil },
            // "Create" still needs the songs when the alert closes.
            set: { _ in }
        )) {
            TextField("Playlist name", text: $name)
            Button("Cancel", role: .cancel) { finish(isCancelled: true) }
            Button("Create") { finish(isCancelled: false) }
        }
    }

    private func finish(isCancelled: Bool) {
        if isCancelled { app.newPlaylistSongs = nil } else { app.createPlaylist(name: name) }
        name = ""
    }
}

/// What the window shows when the library doesn't open.
private struct LibraryFailedView: View {
    let message: String
    let isUnreadable: Bool
    let onRetry: (_ startingOver: Bool) async -> Void
    @State private var isConfirming = false

    var body: some View {
        ContentUnavailableView {
            Label("Library Can't Be Opened", systemImage: "lock.trianglebadge.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { Task { await onRetry(false) } }
                .buttonStyle(.borderedProminent)
            if isUnreadable {
                Button("Start Over…", role: .destructive) { isConfirming = true }
            }
        }
        .confirmationDialog("Delete the copy on \(Device.this)?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Delete and Start Over", role: .destructive) { Task { await onRetry(true) } }
        } message: {
            Text("Songs and changes that hadn't synced are lost. Then import your folder again, or add \(Device.this) to your synced library.")
        }
    }
}
