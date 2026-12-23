import SwiftUI
import SyncKit

extension Binding {
    /// Whether there is a value. Setting it to `false` removes the value.
    func isSet<Wrapped: Sendable>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(get: { wrappedValue != nil }, set: { if !$0 { wrappedValue = nil } })
    }
}

/// The sidebar, the page it picks, and the player under both. The Mac app
/// shows it, and so does the other app on an iPad with enough room.
struct LibraryWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @State private var columns = NavigationSplitViewVisibility.all

    #if os(macOS)
    private static let sidebarWidth: CGFloat = 224
    #else
    private static let sidebarWidth: CGFloat = 264
    #endif

    var body: some View {
        let songsToDelete = app.songsToDelete
        VStack(spacing: 0) {
            NavigationSplitView(columnVisibility: $columns) {
                SidebarView()
                    .navigationSplitViewColumnWidth(min: Self.sidebarWidth - 34, ideal: Self.sidebarWidth, max: 320)
            } detail: {
                switch app.page ?? .library {
                case .library: LibraryPage()
                case .nowPlaying: NowPlayingPage()
                case .playlist(let id): PlaylistPage(id: id).id(id)
                }
            }
            // The page moves over for the sidebar, on an upright iPad too.
            .navigationSplitViewStyle(.balanced)
            Divider()
            PlayerBar()
        }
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
        .onChange(of: library.playlists) { _, _ in
            // Deleted, here or on another device.
            if case .playlist(let id) = app.page, library.playlist(id) == nil { app.page = .library }
        }
    }
}
