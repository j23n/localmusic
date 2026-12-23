import SwiftUI

/// What a window shows: tabs, or the Mac app's sidebar and tables on an iPad
/// with enough room. A narrow window on an iPad gets the tabs too.
struct AppWindow: View {
    @State private var app: AppModel
    @State private var tab: MainTabs.Page
    /// Tries to open the library again, or with `true` deletes this device's
    /// copy first.
    private let onRetry: (_ startingOver: Bool) async -> Void
    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var widthClass

    init(app: AppModel, tab: MainTabs.Page = .library, onRetry: @escaping (_ startingOver: Bool) async -> Void) {
        _app = State(initialValue: app)
        _tab = State(initialValue: tab)
        self.onRetry = onRetry
    }

    /// A large iPhone on its side is wide, but not high enough.
    private var isWide: Bool { widthClass == .regular && UIDevice.current.userInterfaceIdiom == .pad }

    private var hasLibrary: Bool { library.status == .ready && !(library.tracks.isEmpty && library.playlists.isEmpty) }

    var body: some View {
        Group {
            if !isWide {
                MainTabs(page: $tab, onRetry: onRetry)
            } else if hasLibrary {
                PadWindow()
            } else {
                // Opening, the first import, or what went wrong.
                LibraryView(onRetry: onRetry)
            }
        }
        .environment(app)
        .onChange(of: isWide) { _, isWide in
            if isWide {
                if tab == .nowPlaying { app.page = .nowPlaying } else if app.page == .nowPlaying { app.page = .library }
            } else {
                tab = switch app.page ?? .library {
                case .library: .library
                case .nowPlaying: .nowPlaying
                case .playlist: .playlists
                }
            }
        }
    }
}

/// The window with a sidebar, with an iPad's sheets.
private struct PadWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var body: some View {
        @Bindable var app = app
        LibraryWindow()
            .sheet(item: $app.sheet) { sheet in
                switch sheet {
                case .settings: SettingsView()
                case .sync: SyncSheet()
                }
            }
            .sheet(isPresented: $app.isPickingImport) {
                DocumentPicker { library.importSongs(from: $0) }
            }
    }
}

/// Asks for the name of a new playlist.
struct NewPlaylistPrompt: ViewModifier {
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

/// Settings › Sync in a sheet of its own.
struct SyncSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SyncView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

/// Opens the settings. A dot says that something there needs attention.
struct SettingsButton: View {
    let action: () -> Void
    @Environment(SyncStore.self) private var sync
    @AppStorage("crashReportingEnabled") private var crashReportingEnabled = false
    private let crashService = CrashDiagnosticsService.shared

    var body: some View {
        Button(action: action) {
            Image(systemName: "gear")
                .overlay(alignment: .topTrailing) {
                    if !sync.warnings.isEmpty || crashReportingEnabled && crashService.hasPendingCrash {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .accessibilityLabel("Settings")
    }
}
