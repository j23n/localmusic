import SwiftUI

/// The three tabs, with the mini player above the tab bar.
struct MainTabs: View {
    enum Page { case library, nowPlaying, playlists }

    @State var page = Page.library
    /// Tries to open the library again, or with `true` deletes this device's
    /// copy first.
    let onRetry: (_ startingOver: Bool) async -> Void

    var body: some View {
        TabView(selection: $page) {
            LibraryView(onRetry: onRetry)
                .miniPlayer { page = .nowPlaying }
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
                .miniPlayer { page = .nowPlaying }
                .tabItem {
                    Label("Playlists", systemImage: "rectangle.stack.fill")
                }
                .tag(Page.playlists)
        }
    }
}

// MARK: - Mini Player Modifier

private struct MiniPlayerModifier: ViewModifier {
    @Environment(AudioPlayerManager.self) private var player
    let onTap: () -> Void

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom) {
            if player.currentTrack != nil {
                MiniPlayerView(onTap: onTap)
            }
        }
    }
}

private extension View {
    func miniPlayer(onTap: @escaping () -> Void) -> some View {
        modifier(MiniPlayerModifier(onTap: onTap))
    }
}
