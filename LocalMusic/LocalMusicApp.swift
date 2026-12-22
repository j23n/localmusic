import SwiftUI
import SyncKit

@main
struct LocalMusicApp: App {
    @State private var player = AudioPlayerManager()
    @State private var library = LibraryStore()
    @State private var sync = SyncStore()
    @State private var selectedTab = 0
    /// The scene phase as state, because `open` needs its current value after
    /// it has waited.
    @State private var isActive = false

    @Environment(\.scenePhase) private var scenePhase

    init() {
        Log.ui.info("App launched")
        let enabled = UserDefaults.standard.bool(forKey: "crashReportingEnabled")
        CrashDiagnosticsService.shared.setEnabled(enabled)
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                LibraryView { await open(startingOver: $0) }
                    .miniPlayer { selectedTab = 1 }
                    .tabItem {
                        Label("Library", systemImage: "music.note.list")
                    }
                    .tag(0)

                NowPlayingView()
                    .tabItem {
                        Label("Now Playing", systemImage: "play.circle.fill")
                    }
                    .tag(1)

                PlaylistsView()
                    .miniPlayer { selectedTab = 1 }
                    .tabItem {
                        Label("Playlists", systemImage: "rectangle.stack.fill")
                    }
                    .tag(2)
            }
            .environment(player)
            .environment(library)
            .environment(sync)
            .onChange(of: library.tracks) { _, _ in
                player.refreshTrackMetadata { library.track($0) }
            }
            .task {
                LibraryFolder.removeOldFiles()
                await open()
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                Log.ui.debug("Scene phase: \(String(describing: phase))")
                isActive = phase == .active
                if phase == .active, library.status != .ready {
                    // The Keychain may have been locked before.
                    Task { await open() }
                } else {
                    sync.setActive(phase == .active)
                }
            }
            .errorAlert(Binding(get: { library.errorMessage }, set: { library.errorMessage = $0 }))
        }
    }

    /// Unit tests run inside the app, and must not open the real library.
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// - Parameter startingOver: delete this device's copy of the library
    ///   first. The person confirmed it.
    private func open(startingOver: Bool = false) async {
        guard !Self.isTesting else { return }
        #if DEBUG
        let startingOver = startingOver || UITest.startsOver
        #endif
        let store = sync.store, name = UIDevice.current.name
        let kind = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        let isOpen = await library.open {
            let folder = try LibraryFolder.url()
            if startingOver { try LibraryFolder.remove() }
            return MusicVault(engine: try SyncEngine(
                app: MusicVault.app, folder: folder, store: store,
                secrets: KeychainSecretStore(), deviceName: name, deviceKind: kind
            ))
        }
        guard isOpen, let engine = library.vault?.engine else { return }
        player.use(engine, artwork: library.artwork)
        await sync.start(library)
        sync.setActive(isActive)
        #if DEBUG
        if let folder = UITest.syncFolder { sync.pickFolder(folder) }
        if let folder = UITest.musicFolder { library.importSongs(from: folder) }
        #endif
    }
}

#if DEBUG
/// What LocalMusicUITests asks for in the environment. UI tests can't use the
/// system's folder picker.
private enum UITest {
    /// Whether to delete what earlier tests left on the simulator.
    static let startsOver = ProcessInfo.processInfo.environment["UITEST_STARTS_OVER"] != nil
    static let musicFolder = folder("UITEST_MUSIC_FOLDER")
    static let syncFolder = folder("UITEST_SYNC_FOLDER")

    private static func folder(_ name: String) -> URL? {
        ProcessInfo.processInfo.environment[name].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
#endif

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

extension View {
    func miniPlayer(onTap: @escaping () -> Void) -> some View {
        modifier(MiniPlayerModifier(onTap: onTap))
    }
}
