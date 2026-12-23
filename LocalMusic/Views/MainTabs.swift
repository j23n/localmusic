import SwiftUI

/// The three tabs, with the mini player at the bottom, for a narrow window.
struct MainTabs: View {
    private enum Page: CaseIterable {
        case library, nowPlaying, playlists

        var title: String {
            switch self {
            case .library: "Library"
            case .nowPlaying: "Now Playing"
            case .playlists: "Playlists"
            }
        }

        var symbol: String {
            switch self {
            case .library: "music.note.list"
            case .nowPlaying: "play.circle.fill"
            case .playlists: "rectangle.stack.fill"
            }
        }
    }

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

    #if os(macOS)
    // A Mac's own tabs go to the toolbar, where a narrow window has no room.
    var body: some View {
        VStack(spacing: 0) {
            switch page.wrappedValue {
            case .library: LibraryView().miniPlayer()
            case .nowPlaying: NowPlayingView()
            case .playlists: PlaylistsView().miniPlayer()
            }
            Divider()
            HStack(spacing: 0) {
                ForEach(Page.allCases, id: \.self) { tab in
                    TabButton(title: tab.title, symbol: tab.symbol, isSelected: page.wrappedValue == tab) {
                        page.wrappedValue = tab
                    }
                }
            }
            .padding(.vertical, 6)
            .background(.bar)
        }
        .environment(\.horizontalSizeClass, .compact)
    }
    #else
    var body: some View {
        TabView(selection: page) {
            Tab(Page.library.title, systemImage: Page.library.symbol, value: Page.library) {
                LibraryView().miniPlayer()
            }
            Tab(Page.nowPlaying.title, systemImage: Page.nowPlaying.symbol, value: Page.nowPlaying) {
                NowPlayingView()
            }
            Tab(Page.playlists.title, systemImage: Page.playlists.symbol, value: Page.playlists) {
                PlaylistsView().miniPlayer()
            }
        }
    }
    #endif
}

#if os(macOS)
private struct TabButton: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.title3).frame(height: 20)
                Text(title).font(.caption)
            }
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
#endif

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
