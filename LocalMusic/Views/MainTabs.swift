import SwiftUI

/// The three tabs, with the mini player at the bottom, for a narrow window.
struct MainTabs: View {
    private enum Page { case library, nowPlaying, playlists }

    @Environment(AppModel.self) private var app

    private var page: Binding<Page> {
        Binding {
            switch app.page ?? .library {
            case .library: .library
            case .nowPlaying: .nowPlaying
            case .playlists, .playlist: .playlists
            }
        } set: { page in
            switch page {
            case .library: app.page = .library
            case .nowPlaying: app.page = .nowPlaying
            case .playlists: app.page = app.openPlaylist.map { AppModel.Page.playlist($0) } ?? .playlists
            }
        }
    }

    var body: some View {
        TabView(selection: page) {
            LibraryView()
                .miniPlayer()
                .tabItem {
                    Label("Library", systemImage: "music.note.list")
                }
                .tag(Page.library)

            NowPlayingView()
                .tabItem {
                    Label("Now Playing", systemImage: "play.circle.fill")
                }
                .tag(Page.nowPlaying)

            PlaylistsView()
                .miniPlayer()
                .tabItem {
                    Label("Playlists", systemImage: "rectangle.stack.fill")
                }
                .tag(Page.playlists)
        }
    }
}

// MARK: - Mini Player Modifier

private struct MiniPlayerModifier: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(AudioPlayerManager.self) private var player

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom) {
            if player.currentTrack != nil {
                MiniPlayerView { app.page = .nowPlaying }
            }
        }
    }
}

private extension View {
    func miniPlayer() -> some View { modifier(MiniPlayerModifier()) }
}
