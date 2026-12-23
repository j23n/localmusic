import SwiftUI

/// The sidebar, the page it picks, and the player under both, for a window
/// with enough room.
struct LibraryWindow: View {
    @Environment(AppModel.self) private var app
    @State private var columns = NavigationSplitViewVisibility.all

    #if os(macOS)
    private static let sidebarWidth: CGFloat = 224
    #else
    private static let sidebarWidth: CGFloat = 264
    #endif

    var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView(columnVisibility: $columns) {
                SidebarView()
                    .navigationSplitViewColumnWidth(min: Self.sidebarWidth - 34, ideal: Self.sidebarWidth, max: 320)
            } detail: {
                switch app.page ?? .library {
                case .library, .playlists: LibraryPage()
                case .nowPlaying: NowPlayingPage()
                case .playlist(let id): PlaylistPage(id: id).id(id)
                }
            }
            // The page moves over for the sidebar, on an upright iPad too.
            .navigationSplitViewStyle(.balanced)
            Divider()
            PlayerBar()
        }
        .onAppear {
            // The sidebar has the playlists.
            if app.page == .playlists { app.page = .library }
        }
    }
}
