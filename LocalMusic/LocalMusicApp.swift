import SwiftUI
import SyncKit

@main
struct LocalMusicApp: App {
    @State private var stores: AppStores
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    /// For the window, the menus and the settings. On an iPad, each window has
    /// one of its own.
    @State private var app: AppModel
    #else
    @Environment(\.scenePhase) private var scenePhase
    #endif

    init() {
        Log.ui.info("App launched")
        CrashDiagnosticsService.shared.setEnabled(UserDefaults.standard.bool(forKey: "crashReportingEnabled"))
        let stores = AppStores()
        _stores = State(initialValue: stores)
        #if os(macOS)
        _app = State(initialValue: AppModel(player: stores.player, library: stores.library, sync: stores.sync))
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        Window("LocalMusic", id: "main") {
            window(app)
                .frame(minWidth: 380, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
        }
        .defaultSize(width: 1100, height: 720)
        .commands { AppCommands(app: app) }

        Settings {
            SettingsView()
                .frame(width: 560, height: 620)
                .stores(of: app)
        }
        #else
        WindowGroup {
            window(AppModel(player: stores.player, library: stores.library, sync: stores.sync))
                .onChange(of: scenePhase, initial: true) { _, phase in
                    Log.ui.debug("Scene phase: \(String(describing: phase))")
                    stores.setActive(phase == .active)
                }
        }
        #endif
    }

    private func window(_ app: AppModel) -> some View {
        AppWindow(app: app) { await stores.open(startingOver: $0) }
            .environment(stores.library)
            .environment(stores.player)
            .environment(stores.sync)
            .onChange(of: stores.library.tracks) { _, _ in
                stores.player.refreshTrackMetadata { stores.library.track($0) }
            }
            .task { await stores.open() }
    }
}

/// What all windows of the app share, and how the library opens.
@MainActor
final class AppStores {
    let player = AudioPlayerManager()
    let library = LibraryStore()
    let sync = SyncStore()

    #if os(macOS)
    /// A Mac app syncs in the background too, because it keeps running there.
    private var isActive = true
    #else
    /// As a value, because `open` needs the current one after it has waited.
    private var isActive = false
    #endif

    /// Unit tests run inside the app, and must not open the real library.
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func setActive(_ isActive: Bool) {
        self.isActive = isActive
        if isActive, library.status != .ready {
            // The Keychain may have been locked before.
            Task { await open() }
        } else {
            sync.setActive(isActive)
        }
    }

    /// - Parameter startingOver: delete this device's copy of the library
    ///   first. The person confirmed it.
    func open(startingOver: Bool = false) async {
        guard library.vault == nil, !Self.isTesting else { return }
        #if os(macOS)
        SpaceBar.control(player)
        SharedSong.removeAll()
        #else
        LibraryFolder.removeOldFiles()
        #endif
        #if DEBUG
        let startingOver = startingOver || UITest.startsOver
        #endif
        let store = sync.store, name = Device.name, kind = Device.kind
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

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Music goes on playing when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
#endif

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
